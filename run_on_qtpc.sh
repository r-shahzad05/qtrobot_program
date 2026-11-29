#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
gateway_dir="${QTROBOT_GATEWAY_DIR:-${HOME}/qtrobot-service-hub-gateway-ros}"
gateway_repo="${QTROBOT_GATEWAY_REPO:-https://github.com/luxai-qtrobot/qtrobot-service-hub-gateway-ros.git}"
ros2_workspace="${ROS2_WS:-${HOME}/ros2_ws}"
ros_setup="${ROS_SETUP:-/opt/ros/jazzy/setup.bash}"
venv="${project_root}/.venv"
python_bin="${PYTHON_BIN:-python3.12}"
robot_ip="${ROBOT_IP:-}"
ollama_model="deepseek-r1:8b"
vosk_model_name="vosk-model-en-us-0.22"
vosk_model_url="https://alphacephei.com/vosk/models/vosk-model-en-us-0.22.zip"
vosk_model_md5="228741ed058893e403dce60bdd659f42"
vosk_model_path="${VOSK_MODEL_PATH:-${project_root}/${vosk_model_name}}"

usage() {
    cat <<EOF
Usage:
  $0 install              Install dependencies and missing model files
  $0 check                Verify ROS, Python, Ollama, and Vosk setup
  ROBOT_IP=<robot-ip> $0 run

Install may download DeepSeek-R1 8B and the Vosk English model if absent.
Ensure sufficient disk space (about 10 GB if both are downloaded).

Optional environment variables:
  ROS_SETUP             ROS2 setup file (default: /opt/ros/jazzy/setup.bash)
  ROS2_WS               ROS2 workspace (default: ~/ros2_ws)
  QTROBOT_GATEWAY_DIR   Gateway checkout (default: ~/qtrobot-service-hub-gateway-ros)
  PYTHON_BIN            Python 3.12 executable (default: python3.12)
  VOSK_MODEL_PATH       Vosk model directory (default: ${project_root}/${vosk_model_name})
EOF
}

require_file() {
    if [[ ! -f "$1" ]]; then
        echo "Required file not found: $1" >&2
        exit 1
    fi
}

prepare_venv() {
    local requested_version
    requested_version="$("${python_bin}" -c 'import sys; print(".".join(map(str, sys.version_info[:2])))')"

    if [[ -x "${venv}/bin/python" ]]; then
        local current_version
        current_version="$("${venv}/bin/python" -c 'import sys; print(".".join(map(str, sys.version_info[:2])))')"
        if [[ "${current_version}" != "${requested_version}" ]]; then
            echo "Existing .venv uses Python ${current_version}; expected ${requested_version}." >&2
            echo "Back up or remove .venv, then rerun install." >&2
            exit 1
        fi

        "${python_bin}" -m venv --upgrade --system-site-packages "${venv}"
    else
        "${python_bin}" -m venv --system-site-packages "${venv}"
    fi
}

ensure_ollama_model() {
    if ! command -v ollama >/dev/null 2>&1; then
        echo "Ollama is not installed. Install Ollama on this PC before setup." >&2
        echo "See https://ollama.com/download/linux" >&2
        exit 1
    fi

    if ! ollama list >/dev/null 2>&1; then
        echo "Ollama is installed but its local service is unavailable." >&2
        echo "Start the Ollama service, then rerun install." >&2
        exit 1
    fi

    if ! ollama show "${ollama_model}" >/dev/null 2>&1; then
        echo "Downloading ${ollama_model} with Ollama..."
        ollama pull "${ollama_model}"
    fi
}

download_vosk_model() {
    if [[ -d "${vosk_model_path}" ]]; then
        return
    fi

    if [[ -e "${vosk_model_path}" ]]; then
        echo "Vosk model path exists but is not a directory: ${vosk_model_path}" >&2
        exit 1
    fi

    if ! command -v curl >/dev/null 2>&1; then
        echo "curl is required to download the Vosk model." >&2
        exit 1
    fi
    if ! command -v md5sum >/dev/null 2>&1; then
        echo "md5sum is required to verify the downloaded Vosk model." >&2
        exit 1
    fi

    local model_parent download_dir archive
    model_parent="$(dirname "${vosk_model_path}")"
    mkdir -p "${model_parent}"
    download_dir="$(mktemp -d "${model_parent}/.vosk-model-download.XXXXXX")"
    archive="${download_dir}/${vosk_model_name}.zip"

    if ! curl --fail --location --retry 3 "${vosk_model_url}" --output "${archive}"; then
        rm -rf -- "${download_dir}"
        echo "Failed to download the Vosk model." >&2
        exit 1
    fi

    if ! echo "${vosk_model_md5}  ${archive}" | md5sum --check --status; then
        rm -rf -- "${download_dir}"
        echo "Vosk model archive checksum did not match the official checksum." >&2
        exit 1
    fi

    if ! "${venv}/bin/python" - "${archive}" "${download_dir}" "${vosk_model_name}" <<'PY'
import sys
from pathlib import Path, PurePosixPath
from zipfile import ZipFile

archive = Path(sys.argv[1])
destination = Path(sys.argv[2]).resolve()
expected_root = sys.argv[3]

with ZipFile(archive) as model_zip:
    for member in model_zip.infolist():
        member_path = PurePosixPath(member.filename)
        if member_path.is_absolute() or not member_path.parts:
            raise ValueError(f"Unexpected archive path: {member.filename}")
        if member_path.parts[0] != expected_root:
            raise ValueError(f"Unexpected archive entry: {member.filename}")
        resolved_path = (destination / Path(*member_path.parts)).resolve()
        if destination not in resolved_path.parents and resolved_path != destination:
            raise ValueError(f"Unsafe archive path: {member.filename}")
    model_zip.extractall(destination)
PY
    then
        rm -rf -- "${download_dir}"
        echo "Failed to safely extract the Vosk model archive." >&2
        exit 1
    fi

    if [[ ! -d "${download_dir}/${vosk_model_name}" ]]; then
        rm -rf -- "${download_dir}"
        echo "The downloaded archive did not contain ${vosk_model_name}." >&2
        exit 1
    fi

    mv "${download_dir}/${vosk_model_name}" "${vosk_model_path}"
    rm -rf -- "${download_dir}"
}

verify_ollama_model() {
    if ! command -v ollama >/dev/null 2>&1; then
        echo "Ollama is not installed. Install it from https://ollama.com/download/linux." >&2
        exit 1
    fi

    if ! ollama list >/dev/null 2>&1; then
        echo "Ollama's local service is unavailable." >&2
        exit 1
    fi

    if ! ollama show "${ollama_model}" >/dev/null 2>&1; then
        echo "Missing model ${ollama_model}; run: ollama pull ${ollama_model}" >&2
        exit 1
    fi
}

verify_setup() {
    require_file "${ros_setup}"
    require_file "${ros2_workspace}/install/setup.bash"
    require_file "${project_root}/ROS_file/install/setup.bash"

    if [[ ! -x "${venv}/bin/python" ]]; then
        echo "Project virtual environment is missing. Run $0 install." >&2
        exit 1
    fi

    source "${ros_setup}"
    source "${ros2_workspace}/install/setup.bash"
    source "${project_root}/ROS_file/install/setup.bash"
    source "${venv}/bin/activate"

    if ! grep -Eq '^include-system-site-packages = true$' "${venv}/pyvenv.cfg"; then
        echo ".venv does not expose ROS system packages. Run $0 install to repair it." >&2
        exit 1
    fi

    python - <<'PY'
import importlib
import sys

if sys.version_info[:2] != (3, 12):
    raise SystemExit(f"Expected Python 3.12, found {sys.version.split()[0]}")

modules = (
    "ollama",
    "cv2",
    "numpy",
    "deepface",
    "vosk",
    "rclpy",
    "std_msgs.msg",
    "qtrobot_interfaces.msg",
    "qtrobot_interfaces.srv",
)
for module in modules:
    importlib.import_module(module)
    print(f"OK: {module}")

try:
    importlib.import_module("companion_bot.bot_functionality.qt_controller")
except ModuleNotFoundError as exc:
    if exc.name == "rospy":
        raise SystemExit(
            "qt_controller.py requires ROS 1 rospy, but this setup uses ROS 2 Jazzy. "
            "Port that controller to rclpy before running the node."
        ) from exc
    raise
PY
    python -m pip check

    if [[ ! -d "${vosk_model_path}" ]]; then
        echo "Vosk model directory not found: ${vosk_model_path}" >&2
        exit 1
    fi

    verify_ollama_model
    echo "Environment check passed."
}

install_all() {
    require_file "${ros_setup}"

    if ! command -v "${python_bin}" >/dev/null 2>&1; then
        echo "Python 3.12 is required. Set PYTHON_BIN to its executable." >&2
        exit 1
    fi

    if [[ ! -d "${gateway_dir}" ]]; then
        if ! command -v git >/dev/null 2>&1; then
            echo "Git is required to download the QTrobot gateway." >&2
            exit 1
        fi
        git clone "${gateway_repo}" "${gateway_dir}"
    fi

    source "${ros_setup}"
    mkdir -p "${ros2_workspace}/src"

    if [[ ! -e "${ros2_workspace}/src/qtrobot_interfaces" ]]; then
        ln -s "${gateway_dir}/qtrobot_interfaces" \
            "${ros2_workspace}/src/qtrobot_interfaces"
    fi

    cd "${ros2_workspace}"
    colcon build --packages-select qtrobot_interfaces
    source "${ros2_workspace}/install/setup.bash"

    prepare_venv

    "${venv}/bin/python" -m pip install --upgrade pip
    "${venv}/bin/python" -m pip install \
        -r "${gateway_dir}/requirements.txt" \
        -r "${project_root}/requirements-face-detection.txt"

    cd "${project_root}/ROS_file"
    colcon build

    ensure_ollama_model
    download_vosk_model
    verify_setup

    echo "Installation complete."
}

run_all() {
    if [[ -z "${robot_ip}" ]]; then
        echo "Set ROBOT_IP before running, for example:" >&2
        echo "  ROBOT_IP=192.168.1.50 $0 run" >&2
        exit 1
    fi

    verify_setup

    cd "${gateway_dir}"
    python -m gateway.qtrobot_ros2 \
        --ros-args \
        -p "robot_ip:=${robot_ip}" \
        -r __ns:=/qtrobot &
    gateway_pid=$!

    cleanup() {
        kill "${gateway_pid}" 2>/dev/null || true
    }
    trap cleanup EXIT INT TERM

    sleep 2
    ros2 run companion_bot companion_bot_node.py
}

case "${1:-}" in
    install)
        install_all
        ;;
    check)
        verify_setup
        ;;
    run)
        run_all
        ;;
    *)
        usage
        exit 2
        ;;
esac
