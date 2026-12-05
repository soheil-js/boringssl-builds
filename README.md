# BoringSSL Builds

Automated, reproducible-per-commit builds of BoringSSL shared libraries for selected desktop platforms.

The workflow checks the latest published upstream release of `google/boringssl` (<https://github.com/google/boringssl/releases/latest>), builds the exact commit that release tag points to on GitHub-hosted runners, packages the public headers and native libraries, and publishes one GitHub Release containing all platform archives.

## Supported targets

| RID | Runner | Output |
|---|---|---|
| `win-x64` | Windows x64 | `crypto.dll`, `ssl.dll`, import `.lib` files |
| `win-x86` | Windows x64 runner, x86 toolchain | `crypto.dll`, `ssl.dll`, import `.lib` files |
| `win-arm64` | Windows ARM64 | `crypto.dll`, `ssl.dll`, import `.lib` files |
| `linux-x64` | Linux x64 | `libcrypto.so`, `libssl.so` |
| `linux-arm64` | Linux ARM64 | `libcrypto.so`, `libssl.so` |
| `osx-x64` | macOS Intel | `libcrypto.dylib`, `libssl.dylib` |
| `osx-arm64` | macOS Apple Silicon | `libcrypto.dylib`, `libssl.dylib` |
| `android-arm64` | Linux x64 runner + Android NDK (`arm64-v8a`) | `libcrypto.so`, `libssl.so` |
| `android-arm` | Linux x64 runner + Android NDK (`armeabi-v7a`) | `libcrypto.so`, `libssl.so` |
| `android-x86` | Linux x64 runner + Android NDK (`x86`) | `libcrypto.so`, `libssl.so` |
| `android-x64` | Linux x64 runner + Android NDK (`x86_64`) | `libcrypto.so`, `libssl.so` |

Android packages are cross-compiled with the NDK preinstalled on GitHub-hosted Ubuntu runners (`ANDROID_PLATFORM=android-21` by default). Note that Android already ships a system `libcrypto.so`/`libssl.so`; bundle these libraries with your app and make sure they are the ones your code loads.

Runner availability can vary by GitHub plan and repository. If a runner label is unavailable to your repository, change the corresponding `os` value in `.github/workflows/build.yml`.

## Release naming

Releases are named after the upstream release tag:

```text
boringssl-<upstream-release-tag>     e.g. boringssl-0.20261105.0
```

The upstream tag, its commit and the RID are recorded in `build-info.json` inside every ZIP.

Each release contains eleven ZIP archives and `SHA256SUMS.txt`.

Each ZIP contains:

```text
include/openssl/   Public BoringSSL headers
lib/               Shared libraries and Windows import libraries
bin/               Windows DLL files
LICENSE            Upstream license, when present
build-info.json    Upstream commit, RID and checksums
```

## Run locally

Install Git, CMake, Ninja, Python 3, Go, and the platform's native compiler/toolchain.

### Linux

```bash
sudo apt-get install cmake ninja-build python3 git golang nasm perl
bash scripts/build.sh linux-x64 <upstream-commit> <upstream-release-tag>
```

### macOS

```bash
brew install cmake ninja python git go nasm
bash scripts/build.sh osx-arm64 <upstream-commit>
```

### Android

Requires the Android NDK (`ANDROID_NDK_HOME` pointing to it):

```bash
bash scripts/build.sh android-arm64 <upstream-commit>
# also: android-arm, android-x86, android-x64
```

### Windows

Run from a Visual Studio Developer PowerShell with the matching architecture tools enabled:

```powershell
.\scripts\build.ps1 -Rid win-x64 -UpstreamSha <upstream-commit>
# also: win-x86 (x86 tools enabled), win-arm64
```

The scripts create `boringssl/`, `build/`, and `dist/` in the repository root.

## GitHub Actions

The workflow runs when:

- A commit is pushed to `main`.
- It is started manually using **Actions → Build BoringSSL → Run workflow**.
- The daily schedule fires.

The workflow only publishes a release if that upstream release tag has not already been released here. Commits on upstream `main` between releases are ignored.

The repository's Actions setting must allow `GITHUB_TOKEN` to create releases. The workflow declares `contents: write`.

## Important compatibility notes

BoringSSL is not a drop-in, ABI-stable replacement for OpenSSL. It does not promise API or ABI stability. Always consume headers and native binaries from the same release, and pin the upstream commit in downstream projects.

The `BORINGSSL_SHARED_LIBRARY` preprocessor definition may be required when compiling code that includes BoringSSL headers against shared builds. Check the upstream headers and build configuration for the exact revision you consume.

These packages are intended for development and application integration. They are not a promise of FIPS validation or a substitute for reviewing BoringSSL's security and platform requirements.

## License

BoringSSL is maintained by Google. Review the upstream license and notices before redistributing or embedding the binaries.
