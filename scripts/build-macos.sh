#!/usr/bin/env bash
set -euo pipefail

# scripts/build-macos.sh
# Reproducible macOS build for llama.cpp using Homebrew libomp
# Usage examples:
#   ./scripts/build-macos.sh                           # default (clean build, OpenMP on, GGML_NATIVE=OFF)
#   GGML_NATIVE=ON ./scripts/build-macos.sh           # build with native optimizations (may enable extra checks)
#   GGML_NATIVE=ON GGML_INTERNAL_NOSVE=ON ./scripts/build-macos.sh  # enable native but disable SVE
#   CLEAN=0 PARALLEL=8 ./scripts/build-macos.sh       # keep build dir and use 8 threads
#
# Note about SVE on Apple Silicon:
#   Some SVE detection checks compile and run a small binary; on non-SVE macOS
#   systems these runtime checks can hang during CMake configure. To enable
#   CPU optimizations safely without running SVE probes, prefer one of the
#   following:
#
#     # Enable a set of safe ARM CPU variants (dotprod, fp16, i8mm) without GGML_NATIVE
#     GGML_CPU_ALL_VARIANTS=ON GGML_CPU_ARM_ARCH=armv8.5-a+fp16+i8mm ./scripts/build-macos.sh
#
#     # Or enable native mode but explicitly skip SVE runtime checks
#     GGML_NATIVE=ON GGML_INTERNAL_NOSVE=ON ./scripts/build-macos.sh
#
#   The script will also install Homebrew libomp if needed and set the
#   appropriate OpenMP compile/link flags automatically.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# Defaults (can be overridden via environment variables)
: "${CLEAN:=1}"
: "${GGML_NATIVE:=OFF}"
: "${GGML_OPENMP:=ON}"
: "${GGML_BUILD_TYPE:=Release}"
: "${PARALLEL:=$(sysctl -n hw.ncpu 2>/dev/null || echo 4)}"

echo "🔧 Build configuration"
echo "  REPO_ROOT=$REPO_ROOT"
echo "  CLEAN=$CLEAN"
echo "  GGML_NATIVE=$GGML_NATIVE"
echo "  GGML_OPENMP=$GGML_OPENMP"
echo "  GGML_BUILD_TYPE=$GGML_BUILD_TYPE"
echo "  PARALLEL=$PARALLEL"

# Prepare build dir
if [ "$CLEAN" -ne 0 ]; then
  echo "⏳ Creating clean build directory..."
  rm -rf build
  mkdir -p build
fi
cd build

# Compose CMake flags
CMAKE_FLAGS=( "-DCMAKE_BUILD_TYPE=${GGML_BUILD_TYPE}" "-DGGML_NATIVE=${GGML_NATIVE}" "-DGGML_OPENMP=${GGML_OPENMP}" )

if [ "${GGML_INTERNAL_NOSVE:-}" = "ON" ]; then
  CMAKE_FLAGS+=( "-DGGML_INTERNAL_NOSVE=ON" )
fi
if [ -n "${GGML_CPU_ARM_ARCH:-}" ]; then
  CMAKE_FLAGS+=( "-DGGML_CPU_ARM_ARCH=${GGML_CPU_ARM_ARCH}" )
fi

# OpenMP support (Homebrew libomp)
if [ "${GGML_OPENMP}" = "ON" ]; then
  if ! brew list libomp >/dev/null 2>&1; then
    echo "ℹ️  libomp not found — installing via Homebrew..."
    brew install libomp
  fi
  OMPHOME="$(brew --prefix libomp)"
  echo "🔎 Using libomp at: $OMPHOME"

  CMAKE_FLAGS+=( 
    "-DCMAKE_C_FLAGS=-Xpreprocessor -fopenmp -I${OMPHOME}/include"
    "-DCMAKE_CXX_FLAGS=-Xpreprocessor -fopenmp -I${OMPHOME}/include"
    "-DCMAKE_EXE_LINKER_FLAGS=-L${OMPHOME}/lib -lomp -Wl,-rpath,${OMPHOME}/lib"
    "-DCMAKE_SHARED_LINKER_FLAGS=-L${OMPHOME}/lib -lomp -Wl,-rpath,${OMPHOME}/lib"
  )
fi

echo "▶️  Running: cmake .. ${CMAKE_FLAGS[*]}"
cmake .. "${CMAKE_FLAGS[@]}"

echo "▶️  Building (parallel=${PARALLEL})"
cmake --build . --config "${GGML_BUILD_TYPE}" --parallel "${PARALLEL}" --verbose

echo "✅ Build complete — binaries are in: ${REPO_ROOT}/build/bin"
