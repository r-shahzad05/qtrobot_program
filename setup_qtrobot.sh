#!/usr/bin/env bash
set -euo pipefail

workspace="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if [[ -z "${ROS_DISTRO:-}" ]]; then
    echo "ROS is not sourced. Source /opt/ros/<distribution>/setup.bash first." >&2
    exit 1
fi

if ! command -v catkin_make >/dev/null 2>&1; then
    echo "catkin_make is unavailable in the sourced ROS environment." >&2
    exit 1
fi

if [[ ! -e "${workspace}/src/CMakeLists.txt" ]]; then
    if ! command -v catkin_init_workspace >/dev/null 2>&1; then
        echo "catkin_init_workspace is unavailable in the sourced ROS environment." >&2
        exit 1
    fi
    (cd "${workspace}/src" && catkin_init_workspace)
fi

echo "Building companion_bot in ${workspace}"
cd "${workspace}"
catkin_make

echo
echo "Build complete. Source the workspace with:"
echo "  source ${workspace}/devel/setup.bash"
