#!/bin/sh
#
# COPYRIGHT (c) 2026 The Fellowship of SML/NJ (https://smlnj.org)
# All rights reserved.
#
# This script handles building the LLVM code generator library as part
# of the SML/NJ installation process.  It will use available parallelism
# and normally builds a code generator that supports just a single target.
#
# usage: build-llvm.sh [options]
#
# options:
#       -h | -help      -- print help message
#       -debug          -- build a debug release of LLVM (WARNING: debug releases take
#                          much longer to build and are signficantly slower than the
#                          default release builds)
#       -asserts           build a release version with LLVM asserts enabled
#       -docs           -- build LLVM API documentation
#       -config         -- configure, but do not compile
#       -install <dir>  -- specify installation directory; default is this directory
#       -ninja          -- generate build.ninja files (instead of Unix makefiles)
#
set -e

# get location of this script as an absolute path
#
CMDDIR="$(dirname "$0")"
LLVMDIR="$(cd "$CMDDIR" && pwd)"

usage() {
  echo "usage: build-llvm.sh [ options ]"
  echo "options:"
  echo "    -h, -help          print this message and exit"
  echo "    -debug             build a debug version of the LLVM libraries"
  echo "    -asserts           build a release version with LLVM asserts enabled"
  echo "    -docs              build LLVM API documentation"
  echo "    -config            configure, but do not compile"
  echo "    -install <dir>     specify installation directory (default: $CMDDIR)"
  echo "    -ninja             generate build.ninja files (instead of Unix makefiles)"
  exit "$1"
}

CONFIG_ONLY=no
LLVM_BUILD_TYPE=Release
LLVM_ENABLE_ASSERTIONS=OFF
NPROCS=2
GENERATOR="make"

# default place to put the headers, libraries, and tools.
# we expect this to be overridden when building LLVM as part
# of the SML/NJ system
#
INSTALL_PREFIX="$LLVMDIR"

# system specific defaults
#
case $(uname -s) in
  Darwin)
    case $(uname -p) in
      arm) # on arm processors, we only use the performance cores
        NPROCS=$(sysctl -n hw.perflevel0.physicalcpu)
        ;;
      *) # otherwise use the physical core count
        NPROCS=$(sysctl -n hw.physicalcpu)
        ;;
    esac
  ;;
  Linux)
    if command -v nproc >/dev/null 2>&1; then
      # NPROCS reports the number of hardware threads, which is usually twice the
      # number of actual cores, so we will divide by two.
      NPROCS=$(nproc --all)
      if [ "$NPROCS" -gt 4 ] ; then
         NPROCS=$((NPROCS / 2))
      fi
    fi
  ;;
  *)
    echo "build-llvm.sh: unsupported system"
    exit 1
  ;;
esac

# process command-line arguments
#
BUILD_CFGC=no
while [ "$#" != "0" ] ; do
  arg=$1; shift
  case $arg in
    -h|-help)
      usage 0
      ;;
    -debug)
      LLVM_BUILD_TYPE=Debug
      ;;
    -asserts)
      LLVM_ENABLE_ASSERTIONS=ON
      ;;
    -docs)
      BUILD_DOCS=yes
      ;;
    -config)
      CONFIG_ONLY=yes
      ;;
    -install)
      if [ "$#" != "0" ] ; then
        INSTALL_PREFIX=$1; shift
      else
        echo "build-llvm.sh: missing installation path"
        usage 1
      fi
      ;;
    -ninja)
      GENERATOR="ninja"
      ;;
    *)
      echo "build-llvm.sh: invalid option '$arg'"
      usage 1
      ;;
  esac
done

# most of the definitions are specified in the CMakeLists.txt file,
# but we define a few here based on the command-line options
#
if [ $LLVM_BUILD_TYPE = "Debug" ] ; then
  if [ $LLVM_ENABLE_ASSERTIONS = "ON" ] ; then
    LLVM_ENABLE_ASSERTIONS="OFF"
  fi
fi

CMAKE_DEFS="\
  -DLLVM_BUILD_TYPE=$LLVM_BUILD_TYPE \
  -DLLVM_TARGETS_TO_BUILD=Native \
  -DCMAKE_INSTALL_PREFIX=$INSTALL_PREFIX \
  -DLLVM_ENABLE_DUMP=ON \
  -DLLVM_ENABLE_ASSERTIONS=$LLVM_ENABLE_ASSERTIONS \
"

if [ $LLVM_ENABLE_ASSERTIONS = "ON" ] ; then
  CMAKE_DEFS="$CMAKE_DEFS -DLLVM_ENABLE_ABI_BREAKING_CHECKS=OFF"
fi

if [ x"$BUILD_DOCS" = xyes ] ; then
  CMAKE_DEFS="$CMAKE_DEFS -DLLVM_BUILD_DOCS=ON -DLLVM_INCLUDE_DOCS=ON -DLLVM_ENABLE_DOXYGEN=ON"
fi

# remove the build directory if it exists
#
if [ -d build ] ; then
  echo  "$0: removing existing build etc. directories"
  rm -rf build bin lib include
fi

if [ x"$GENERATOR" = xmake ] ; then
  CMAKE_GENERATOR="Unix Makefiles"
elif [ x"$GENERATOR" = xninja ] ; then
  CMAKE_GENERATOR="Ninja"
else
  # default
  CMAKE_GENERATOR="Unix Makefiles"
fi

echo "build-llvm.sh: configuring build"
echo "  cmake -S . -B build -G \"$CMAKE_GENERATOR\" $CMAKE_DEFS .."
cmake -S . -B build -G "$CMAKE_GENERATOR" $CMAKE_DEFS || exit 1

if [ x"$CONFIG_ONLY" = xno ] ; then

  echo "build-llvm.sh: building LLVM on $NPROCS cores"
  echo "  cmake --build build --parallel $NPROCS --target install"
  cmake --build build --parallel "$NPROCS" --target install
fi
