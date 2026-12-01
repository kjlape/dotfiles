"""Run with: python3 -m unittest discover -s tests -v"""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "stow-xdg/.config/wireplumber/acp-paths-override.sh"
STOCK = Path("/usr/share/alsa-card-profile/mixer/paths")

SPEAKER = """[General]
description-key = analog-output-speaker
priority = 100

[Jack Headphone]
state.plugged = no
state.unplugged = unknown

[Jack Speaker]
state.plugged = no
state.unplugged = unknown
"""


class AcpPathsOverrideTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.src = self.root / "stock"
        self.src.mkdir()
        (self.src / "analog-output-speaker.conf").write_text(SPEAKER)
        (self.src / "analog-output-headphones.conf").write_text("priority = 99\n")
        self.dest = self.root / "run" / "acp-paths"
        self.dmi = self.root / "dmi"
        self.set_model("Framework", "Laptop 13 Pro (Intel Core Ultra Series 3)")

    def set_model(self, vendor, product):
        self.dmi.mkdir(exist_ok=True)
        (self.dmi / "sys_vendor").write_text(vendor + "\n")
        (self.dmi / "product_name").write_text(product + "\n")

    def build(self, src=None):
        env = {**os.environ, "ACP_STOCK_PATHS": str(src or self.src), "ACP_DMI_DIR": str(self.dmi)}
        return subprocess.run([str(SCRIPT), str(self.dest)], env=env, capture_output=True, text=True, check=True)

    def test_patches_speaker_and_links_the_rest(self):
        self.build()
        speaker = (self.dest / "analog-output-speaker.conf").read_text()
        self.assertIn("priority = 98\n", speaker)
        self.assertIn("[Jack Headphone]\nstate.plugged = unknown\n", speaker)
        # Other jacks keep their stock rules.
        self.assertIn("[Jack Speaker]\nstate.plugged = no\n", speaker)
        self.assertFalse((self.dest / "analog-output-speaker.conf").is_symlink())
        headphones = self.dest / "analog-output-headphones.conf"
        self.assertEqual(os.readlink(headphones), str(self.src / "analog-output-headphones.conf"))

    def test_rerun_replaces_previous_build(self):
        self.build()
        self.build()
        self.assertEqual(sorted(p.name for p in self.dest.iterdir()),
                         ["analog-output-headphones.conf", "analog-output-speaker.conf"])
        self.assertEqual([p for p in self.dest.parent.iterdir() if p != self.dest], [])

    def test_other_machines_get_stock_paths(self):
        self.set_model("Framework", "Laptop 13 (AMD Ryzen 7040Series)")
        result = self.build()
        self.assertIn("not enabled for 'Framework|Laptop 13 (AMD Ryzen 7040Series)'", result.stderr)
        self.assertEqual(os.readlink(self.dest), str(self.src))

    def test_missing_dmi_gets_stock_paths(self):
        for f in self.dmi.iterdir():
            f.unlink()
        self.build()
        self.assertEqual(os.readlink(self.dest), str(self.src))

    def test_falls_back_to_stock_when_file_changed(self):
        (self.src / "analog-output-speaker.conf").write_text("priority = 70\n")
        result = self.build()
        self.assertIn("using stock paths", result.stderr)
        self.assertEqual(os.readlink(self.dest), str(self.src))

    @unittest.skipUnless((STOCK / "analog-output-speaker.conf").is_file(), "no system ACP paths")
    def test_patch_still_applies_to_installed_pipewire(self):
        result = self.build(STOCK)
        self.assertNotIn("using stock paths", result.stderr)
        self.assertTrue(self.dest.is_dir() and not self.dest.is_symlink())


if __name__ == "__main__":
    unittest.main()
