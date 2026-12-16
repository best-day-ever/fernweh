#!/usr/bin/env bash
# Exercise production input, audio and crypto before the full media/RPM build.
# No GPU or installed product is required; use the same pinned build inputs.
set -euo pipefail
host_build=${1:?Host build output directory required}
root=${PLANK_SOURCE_ROOT:?source worktree required}
host_source="$root/apps/host/linux"
test_build_jobs=${PLANK_TEST_BUILD_JOBS:-2}
if [[ ! $test_build_jobs =~ ^[12]$ ]]; then
  echo 'PLANK_TEST_BUILD_JOBS must be 1 or 2' >&2
  exit 2
fi
ffmpeg_dir=${PLANK_HOST_FFMPEG_ROOT:?prepared Host FFmpeg root required}
test -f "$ffmpeg_dir/include/libavutil/pixfmt.h"
test -f "$ffmpeg_dir/lib/libavcodec.a"
source "$root/scripts/package/package-version.sh"
plank_load_package_version "$root"
env BRANCH=plank-package BUILD_VERSION="$PLANK_PACKAGE_VERSION" \
  COMMIT="$(git -C "$host_source" rev-parse HEAD)" \
  cmake -S "$host_source" -B "$host_build" \
    -DFFMPEG_PREPARED_BINARIES="$ffmpeg_dir" -DBUILD_TESTS=ON
# Coverage-enabled test objects are larger than production objects.
cmake --build "$host_build" --parallel "$test_build_jobs" --target test_sunshine
(
  cd "$host_source"
  "$host_build/tests/test_sunshine" --gtest_color=no \
    --gtest_filter='InputConfigDefaults.*:InputRetainedSessionTest.*:PointerCapture.*:RawHidTablet.*:RawHidContactIo.*:NormalizedPen.*:ReliableQueue.*:PlankBitrate.*:BitrateDelivery.*:CursorShapeDelivery.*:CudaPrimaryContext.*:CudaStreamWork.*:SessionContext.*:ConfigParserTest.*:ConfigConsistencyTest.*' \
    --gtest_repeat=25 --gtest_shuffle --gtest_random_seed=837
)
# The full Host tests skip kernel-UHID cases on a builder. Run the link-wrapped
# component fixture too: it exercises actual endpoint creation, suspension,
# reservation cleanup and reattachment without touching any input devices.
fixture_build="$host_build/cmake-build-input-lifecycle"
cxx_compiler=/opt/rh/gcc-toolset-14/root/usr/bin/g++
test -x "$cxx_compiler"
cmake -S "$root/tests/input/linux-recovery" -B "$fixture_build" \
  -DCMAKE_BUILD_TYPE=Debug -DCMAKE_CXX_COMPILER="$cxx_compiler" \
  -DPLANK_BOOST_SOURCE_DIR="${PLANK_BOOST_SOURCE_DIR:?qualified Boost source required}" \
  -DPLANK_FFMPEG_INCLUDE="$ffmpeg_dir/include"
cmake --build "$fixture_build" --parallel "$test_build_jobs"
if rg -l --glob '*.o.d' '/usr/(local/)?include/boost/' \
    "$fixture_build/CMakeFiles/input-recovery.dir"; then
  echo 'Host input fixture used system Boost headers instead of the pinned source' >&2
  exit 1
fi
"$fixture_build/input-recovery" --gtest_color=no \
  --gtest_repeat=25 --gtest_shuffle --gtest_random_seed=837
"$fixture_build/host-core-tests" --gtest_color=no \
  --gtest_repeat=25 --gtest_shuffle --gtest_random_seed=837
timeout 20 "$fixture_build/audio-recovery" --gtest_color=no
echo 'host_input_lifecycle_gate=pass hardware_acceptance=not-performed'
