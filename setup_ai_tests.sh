#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
python_bin="${PYTHON_BIN:-python3}"
venv_dir="${project_root}/.venv"
venv_python="${venv_dir}/bin/python"
vosk_model_path="${VOSK_MODEL_PATH:-${project_root}/vosk-model-en-us-0.22}"
vosk_model_url="https://alphacephei.com/vosk/models/vosk-model-en-us-0.22.zip"
ollama_model="deepseek-r1:8b"

if ! command -v "${python_bin}" >/dev/null 2>&1; then
    echo "Python executable not found: ${python_bin}" >&2
    exit 1
fi

if [[ -d "${venv_dir}" && ! -x "${venv_python}" ]]; then
    echo "The existing .venv is incomplete. Recreate it on this machine, then rerun this script." >&2
    exit 1
fi

if [[ ! -d "${venv_dir}" ]]; then
    if ! "${python_bin}" -m venv "${venv_dir}"; then
        echo "Could not create the virtual environment. Install python3-venv and retry." >&2
        exit 1
    fi
fi

"${venv_python}" -m pip install --upgrade pip
"${venv_python}" -m pip install -r "${project_root}/requirements-face-detection.txt"

if [[ "${vosk_model_path}" != /* ]]; then
    vosk_model_path="${project_root}/${vosk_model_path}"
fi

if [[ -f "${vosk_model_path}/am/final.mdl" ]]; then
    echo "Vosk model already available at ${vosk_model_path}"
elif [[ -e "${vosk_model_path}" ]]; then
    echo "Vosk model directory exists but is incomplete: ${vosk_model_path}" >&2
    exit 1
else
    if ! command -v curl >/dev/null 2>&1; then
        echo "curl is required to download the Vosk model." >&2
        exit 1
    fi

    model_parent="$(dirname -- "${vosk_model_path}")"
    mkdir -p "${model_parent}"
    archive="$(mktemp "${TMPDIR:-/tmp}/vosk-model.XXXXXX.zip")"
    trap 'rm -f -- "${archive}"' EXIT

    echo "Downloading Vosk model..."
    curl -fL --retry 3 --progress-bar \
        "${vosk_model_url}" \
        --output "${archive}"
    "${venv_python}" -m zipfile -e "${archive}" "${model_parent}"

    extracted_model="${model_parent}/vosk-model-en-us-0.22"
    if [[ "${extracted_model}" != "${vosk_model_path}" ]]; then
        if [[ ! -d "${extracted_model}" ]]; then
            echo "Vosk archive did not contain the expected model directory." >&2
            exit 1
        fi
        mv -- "${extracted_model}" "${vosk_model_path}"
    fi

    if [[ ! -f "${vosk_model_path}/am/final.mdl" ]]; then
        echo "Vosk model extraction was incomplete: ${vosk_model_path}" >&2
        exit 1
    fi
fi

if ! command -v ollama >/dev/null 2>&1; then
    echo "Ollama is not installed. Install Ollama, then rerun this script." >&2
    exit 1
fi

if ! ollama list >/dev/null 2>&1; then
    echo "Ollama is not responding. Start its service, then rerun this script." >&2
    exit 1
fi

echo "Downloading Ollama model ${ollama_model}..."
ollama pull "${ollama_model}"

echo "Downloading DeepFace emotion-model weights..."
"${venv_python}" - <<'PY'
import numpy as np
from deepface import DeepFace

DeepFace.analyze(
    img_path=np.zeros((224, 224, 3), dtype=np.uint8),
    actions=["emotion"],
    detector_backend="opencv",
    enforce_detection=False,
    silent=True,
)
print("DeepFace emotion model is ready.")
PY

echo
echo "AI test setup complete."
echo "Activate the Python environment with:"
echo "  source ${venv_dir}/bin/activate"
echo "Vosk model path: ${vosk_model_path}"
