# Forces CMake to target Windows ARM64 regardless of the architecture of the
# cmake.exe binary itself (which may be an emulated x64 build on ARM64 runners).
set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR ARM64)
