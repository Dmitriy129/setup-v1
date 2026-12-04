"""Installer regression tests. No root, network, or Docker daemon required."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SOURCE = Path(__file__).resolve().parents[1]


class SetupTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="setup-v1-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        for name in ("scripts", "modules", "config"):
            shutil.copytree(SOURCE / name, self.root / name)
        for name in ("compose.yaml", "install.sh"):
            shutil.copy2(SOURCE / name, self.root / name)
        # A caller's Compose variables must not alter test projects.
        self.environ = {k: v for k, v in os.environ.items() if not k.startswith("COMPOSE_")}

    def run_script(self, script, *args, success=True):
        result = subprocess.run(
            ["bash", str(self.root / script), *args],
            cwd=self.root, env=self.environ, capture_output=True, text=True,
        )
        if success:
            self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout)
        return result

    def configure(self, *args, **kwargs):
        return self.run_script("scripts/configure.sh", *args, **kwargs)

    def env(self):
        return dict(line.split("=", 1) for line in (self.root / ".env").read_text().splitlines() if "=" in line)

    def test_default_postgres_https_and_permissions(self):
        self.configure("--domain", "N8N.Example.com")
        env = self.env()
        self.assertEqual(env["DOMAIN"], "n8n.example.com")
        self.assertEqual(env["PUBLIC_URL"], "https://n8n.example.com")
        self.assertEqual(env["SETUP_MODULES"], "postgres")
        self.assertEqual(env["COMPOSE_FILE"], "compose.yaml:modules/postgres/compose.yaml")
        secrets = [env[key] for key in ("N8N_ENCRYPTION_KEY", "RUNNERS_AUTH_TOKEN", "POSTGRES_PASSWORD", "N8N_DB_PASSWORD")]
        for secret in secrets:
            self.assertRegex(secret, r"^[a-f0-9]{64}$")
        self.assertEqual(len(set(secrets)), 4)
        self.assertEqual((self.root / ".env").stat().st_mode & 0o777, 0o600)

    def test_rerun_is_idempotent_and_domain_change_keeps_secrets(self):
        self.configure("--domain", "n8n.example.com")
        before = (self.root / ".env").read_bytes()
        self.configure()
        self.assertEqual(before, (self.root / ".env").read_bytes())
        env = self.env()
        self.configure("--domain", "other.example.com", "--timezone", "UTC")
        for key in ("N8N_ENCRYPTION_KEY", "RUNNERS_AUTH_TOKEN", "POSTGRES_PASSWORD", "N8N_DB_PASSWORD", "N8N_VERSION"):
            self.assertEqual(env[key], self.env()[key])
        self.assertEqual(self.env()["PUBLIC_URL"], "https://other.example.com")

    def test_invalid_inputs_leave_no_configuration(self):
        bad = [[], ["--local"], ["--domain"], ["--unknown"], ["--domain", "localhost"],
               ["--domain", "127.0.0.1"], ["--domain", "https://n8n.example.com"],
               ["--domain", "n8n.example.com:443"], ["--domain", "-n8n.example.com"],
               ["--domain", "a..com"], ["--domain", "a.com."], ["--domain", "a.local"],
               ["--domain", "a" * 64 + ".com"], ["--domain", "a.com\nMALICIOUS=1"],
               ["--domain", "a.com", "--timezone", "../../etc/passwd"],
               ["--domain", "a.com", "--modules", "../postgres"],
               ["--domain", "a.com", "--modules", "missing"],
               ["--domain", "a.com", "--modules", "postgres,postgres"],
               ["--domain", "a.com", "--modules", "postgres,"]]
        for args in bad:
            with self.subTest(args=args):
                self.configure(*args, success=False)
                self.assertFalse((self.root / ".env").exists())

    def test_database_switch_is_refused_in_both_directions(self):
        for first, second in (("postgres", "none"), ("none", "postgres")):
            self.configure("--domain", "n8n.example.com", "--modules", first)
            before = (self.root / ".env").read_bytes()
            self.configure("--modules", second, success=False)
            self.assertEqual(before, (self.root / ".env").read_bytes())
            (self.root / ".env").unlink()

    def test_missing_secret_does_not_replace_credentials(self):
        self.configure("--domain", "n8n.example.com")
        path = self.root / ".env"
        path.write_text("\n".join(line for line in path.read_text().splitlines() if not line.startswith("N8N_ENCRYPTION_KEY=")) + "\n")
        before = path.read_bytes()
        self.configure(success=False)
        self.assertEqual(before, path.read_bytes())
        self.assertFalse((self.root / ".setup.lock").exists())

    def test_dotenv_is_not_executed(self):
        self.configure("--domain", "n8n.example.com")
        with (self.root / ".env").open("a") as file:
            file.write("CUSTOM=$(touch PWNED)\n")
        self.configure()
        self.assertFalse((self.root / "PWNED").exists())

    def test_lock_and_symlink_are_refused(self):
        (self.root / ".setup.lock").mkdir()
        self.configure("--domain", "n8n.example.com", success=False)
        (self.root / ".setup.lock").rmdir()
        outside = self.root / "other"
        outside.write_text("keep me")
        (self.root / ".env").symlink_to(outside)
        self.configure("--domain", "n8n.example.com", success=False)
        self.assertEqual(outside.read_text(), "keep me")

    def test_custom_module_can_be_added(self):
        self.configure("--domain", "n8n.example.com")
        (self.root / "modules" / "demo").mkdir()
        (self.root / "modules" / "demo" / "compose.yaml").write_text("services: {}\n")
        self.configure("--modules", "postgres,demo")
        self.assertEqual(self.env()["COMPOSE_FILE"], "compose.yaml:modules/postgres/compose.yaml:modules/demo/compose.yaml")

    def test_bootstrap_argument_errors_precede_system_changes(self):
        for args in ([], ["--repo"], ["--repo", "https://github.com/x/y"],
                     ["--repo", "x/y", "--ref", "../main"],
                     ["--repo", "x/y", "--dir", "/"],
                     ["--repo", "x/y", "--local"]):
            self.run_script("install.sh", *args, success=False)

    def test_start_requires_valid_https_before_reporting_success(self):
        self.configure("--domain", "n8n.example.com")
        bin_path = self.root / "bin"
        bin_path.mkdir()
        commands = {
            "docker": '#!/bin/sh\nexit 0\n',
            "sleep": '#!/bin/sh\nexit 0\n',
            "curl": '#!/bin/sh\nprintf "%s\\n" "$*" >> "$TEST_CURL_LOG"\nexit "$TEST_CURL_EXIT"\n',
        }
        for name, script in commands.items():
            path = bin_path / name
            path.write_text(script)
            path.chmod(0o755)
        self.environ["PATH"] = str(bin_path) + os.pathsep + os.environ["PATH"]
        self.environ["TEST_CURL_LOG"] = str(self.root / "curl.log")
        self.environ["TEST_CURL_EXIT"] = "22"
        failure = self.run_script("scripts/start.sh", success=False)
        self.assertNotIn("Готово:", failure.stdout)
        self.assertIn("HTTPS пока недоступен", failure.stderr)
        self.environ["TEST_CURL_EXIT"] = "0"
        success = self.run_script("scripts/start.sh")
        self.assertIn("Готово: https://n8n.example.com", success.stdout)
        requests = (self.root / "curl.log").read_text().splitlines()
        self.assertEqual(len(requests), 37)
        self.assertIn("--resolve n8n.example.com:443:127.0.0.1", requests[-1])
        self.assertIn("https://n8n.example.com/healthz/readiness", requests[-1])
        self.assertNotIn("--insecure", requests[-1])
        self.assertNotIn("-k", requests[-1].split())

    @unittest.skipUnless(shutil.which("docker"), "Docker CLI is required for Compose validation")
    def test_compose_postgres_and_sqlite(self):
        for modules in ("postgres", "none"):
            with self.subTest(modules=modules):
                self.configure("--domain", "n8n.example.com", "--modules", modules)
                result = subprocess.run(["docker", "compose", "config", "--format", "json"],
                                        cwd=self.root, env=self.environ, capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                config = json.loads(result.stdout)
                services = config["services"]
                self.assertEqual(set(services), {"caddy", "n8n", "runners"} | ({"postgres"} if modules == "postgres" else set()))
                self.assertEqual({p["published"] for p in services["caddy"]["ports"]}, {"80", "443"})
                for name, service in services.items():
                    self.assertEqual(service["restart"], "unless-stopped")
                    if name != "caddy":
                        self.assertFalse(service.get("ports"))
                n8n = services["n8n"]
                self.assertEqual(n8n["environment"]["N8N_WEBHOOK_URL"], "https://n8n.example.com/")
                self.assertEqual(n8n["environment"]["N8N_SECURE_COOKIE"], "true")
                self.assertEqual(n8n["image"].rsplit(":", 1)[1], services["runners"]["image"].rsplit(":", 1)[1])
                if modules == "postgres":
                    self.assertEqual(n8n["environment"]["DB_TYPE"], "postgresdb")
                    self.assertEqual(n8n["environment"]["DB_POSTGRESDB_USER"], "n8n")
                    self.assertEqual(n8n["depends_on"]["postgres"]["condition"], "service_healthy")
                    for volume in services["postgres"]["volumes"]:
                        if volume["type"] == "bind":
                            self.assertTrue(Path(volume["source"]).is_file())
                else:
                    self.assertEqual(n8n["environment"]["DB_TYPE"], "sqlite")
                (self.root / ".env").unlink()


if __name__ == "__main__":
    unittest.main(verbosity=2)

