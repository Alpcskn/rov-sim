import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
os.environ.setdefault("STEP_IN", os.path.join(HERE, "UTRAS_site_versiyon.step"))
os.environ.setdefault("STEP_OUT", os.path.join(HERE, "out", "utras_parts"))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import convert_step_freecad
