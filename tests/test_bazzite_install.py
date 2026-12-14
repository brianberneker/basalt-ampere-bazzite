import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "install-bazzite.sh"


@unittest.skipUnless(shutil.which("bash"), "bash is required")
class BazziteInstallerArgumentsTest(unittest.TestCase):
    def run_installer(self, *args):
        with tempfile.TemporaryDirectory() as home:
            result = subprocess.run(
                ["bash", str(SCRIPT), *args],
                env={**os.environ, "HOME": home},
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(list(Path(home).iterdir()), [])
        return result

    def test_help_requires_no_installation(self):
        result = self.run_installer("--help")
        self.assertEqual(result.returncode, 0)
        self.assertIn("--model", result.stdout)
        self.assertIn("--download", result.stdout)

    def test_invalid_options_stop_before_installation(self):
        for args in (("--model",), ("--download", "--model", "model.basalt"), ("--unknown",)):
            with self.subTest(args=args):
                result = self.run_installer(*args)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Error:", result.stderr)


if __name__ == "__main__":
    unittest.main()
