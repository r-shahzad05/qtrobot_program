#!/usr/bin/env python3

from setuptools import setup

from catkin_pkg.python_setup import generate_distutils_setup


setup(
    **generate_distutils_setup(
        packages=[
            "companion_bot",
            "companion_bot.bot_functionality",
        ],
        package_dir={"companion_bot": "."},
    ),
    package_data={
        "companion_bot.bot_functionality": [
            "bot_personality.txt",
            "important_memories.txt",
        ],
    },
)
