#!/usr/bin/env bash

set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

SOURCE_DIR="${ROOT_DIR}/boringssl"
BUILD_DIR="${ROOT_DIR}/build"
OUTPUT_DIR="${ROOT_DIR}/dist"

RID="${1:?Usage: build.sh <rid> [upstream-sha] [upstream-version]}"
UPSTREAM_SHA="${2:-HEAD}"
UPSTREAM_VERSION="${3:-unknown}"

ANDROID_ABI=""
case "${RID}" in
  linux-x64|linux-arm64|osx-x64|osx-arm64)
    ;;
  android-arm64) ANDROID_ABI="arm64-v8a" ;;
  android-arm)   ANDROID_ABI="armeabi-v7a" ;;
  android-x86)   ANDROID_ABI="x86" ;;
  android-x64)   ANDROID_ABI="x86_64" ;;
  *)
    echo "Unsupported RID for build.sh: ${RID}" >&2
    exit 2
    ;;
esac

REQUIRED_TOOLS=(git cmake ninja python3 go perl)
if [[ "${RID}" == "linux-x64" || "${RID}" == "osx-x64" ]]; then
  REQUIRED_TOOLS+=(nasm)
fi

# Android: locate the NDK (preinstalled on GitHub-hosted Ubuntu runners).
ANDROID_PLATFORM="${ANDROID_PLATFORM:-android-21}"
NDK_DIR=""
if [[ -n "${ANDROID_ABI}" ]]; then
  for candidate in \
    "${ANDROID_NDK_LATEST_HOME:-}" \
    "${ANDROID_NDK_HOME:-}" \
    "${ANDROID_NDK_ROOT:-}" \
    "${ANDROID_NDK:-}"; do
    if [[ -n "${candidate}" && -f "${candidate}/build/cmake/android.toolchain.cmake" ]]; then
      NDK_DIR="${candidate}"
      break
    fi
  done
  if [[ -z "${NDK_DIR}" ]]; then
    echo "Android NDK not found. Set ANDROID_NDK_HOME to an NDK directory." >&2
    exit 1
  fi
fi

for tool in "${REQUIRED_TOOLS[@]}"; do
  if ! command -v "${tool}" >/dev/null 2>&1; then
    echo "Required tool not found: ${tool}" >&2
    exit 1
  fi
done

echo "========================================"
echo " BoringSSL shared-library build"
echo " RID: ${RID}"
echo " Upstream release: ${UPSTREAM_VERSION}"
echo " Upstream revision: ${UPSTREAM_SHA}"
echo "========================================"

if [[ ! -d "${SOURCE_DIR}/.git" ]]; then
  rm -rf "${SOURCE_DIR}"
  git clone --filter=blob:none https://github.com/google/boringssl.git "${SOURCE_DIR}"
fi

git -C "${SOURCE_DIR}" fetch origin --prune
if [[ "${UPSTREAM_SHA}" != "HEAD" ]]; then
  git -C "${SOURCE_DIR}" fetch origin "${UPSTREAM_SHA}"
fi
git -C "${SOURCE_DIR}" checkout --detach "${UPSTREAM_SHA}"

rm -rf "${BUILD_DIR}"

CMAKE_ARGS=(
  -S "${SOURCE_DIR}"
  -B "${BUILD_DIR}"
  -G Ninja
  -DCMAKE_BUILD_TYPE=Release
  -DBUILD_SHARED_LIBS=ON
)

if [[ -n "${ANDROID_ABI}" ]]; then
  echo "Android NDK: ${NDK_DIR}"
  echo "Android ABI: ${ANDROID_ABI} (${ANDROID_PLATFORM})"
  CMAKE_ARGS+=(
    -DCMAKE_TOOLCHAIN_FILE="${NDK_DIR}/build/cmake/android.toolchain.cmake"
    -DANDROID_ABI="${ANDROID_ABI}"
    -DANDROID_PLATFORM="${ANDROID_PLATFORM}"
    # Android 15+ devices may use 16 KB pages; ignored by older NDKs.
    -DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON
    # Tests/benchmarks cannot run on the host and are not packaged.
    -DBUILD_TESTING=OFF
  )
fi

cmake "${CMAKE_ARGS[@]}"

cmake --build "${BUILD_DIR}" --parallel

python3 "${ROOT_DIR}/scripts/package.py" \
  --source "${SOURCE_DIR}" \
  --build "${BUILD_DIR}" \
  --rid "${RID}" \
  --output "${OUTPUT_DIR}" \
  --upstream-sha "${UPSTREAM_SHA}" \
  --upstream-version "${UPSTREAM_VERSION}"

ZIP_PATH="${OUTPUT_DIR}/boringssl-${RID}.zip"
if [[ ! -f "${ZIP_PATH}" ]]; then
  echo "Expected output package was not created: ${ZIP_PATH}" >&2
  exit 1
fi

echo "Build and packaging completed: ${ZIP_PATH}"