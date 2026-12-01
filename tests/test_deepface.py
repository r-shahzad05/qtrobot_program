#!/usr/bin/env python3

import argparse
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(
        description="Run DeepFace emotion analysis on an image without ROS or a camera."
    )
    parser.add_argument(
        "image",
        nargs="?",
        type=Path,
        help="optional local image; a synthetic image is used if omitted",
    )
    args = parser.parse_args()

    import numpy as np
    from deepface import DeepFace

    if args.image is not None:
        if not args.image.is_file():
            raise SystemExit(f"Image file not found: {args.image}")
        image = str(args.image)
    else:
        image = np.zeros((224, 224, 3), dtype=np.uint8)

    results = DeepFace.analyze(
        img_path=image,
        actions=["emotion"],
        detector_backend="opencv",
        enforce_detection=False,
        silent=True,
    )
    if isinstance(results, dict):
        results = [results]

    for result in results:
        print(f"Dominant emotion: {result.get('dominant_emotion', 'unknown')}")


if __name__ == "__main__":
    main()
