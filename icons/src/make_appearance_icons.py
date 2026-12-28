#!/usr/bin/env python3
"""EXTERNAL IOS — compat entry point.

O ícone do fork WQ Files (pasta/lock/teal) foi substituído pelo ícone novo do
EXTERNAL IOS. Os três PNGs (default, dark e tinted) agora são gerados do zero
por `Design/Icon/generate_app_icons.py`:

    python3 external-ios/icons/src/make_appearance_icons.py

Mantido apenas como atalho para não quebrar hábitos/scripts antigos.
Requer Pillow + numpy.
"""
import os
import runpy

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
GENERATOR = os.path.join(ROOT, "Design", "Icon", "generate_app_icons.py")

if __name__ == "__main__":
    runpy.run_path(GENERATOR, run_name="__main__")
