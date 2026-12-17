"""The base of every load-test scenario: a Locust user that logs in to a Frappe
site like a browser does and calls whitelisted methods.

load-test.sh runs Locust with this folder on the path, so a scenario starts
with `from frappe_user import FrappeUser`. It reads:

  LOAD_TEST_SITE      the site, sent as X-Frappe-Site-Name: the server is
                      reached on 127.0.0.1, whose name resolves to no site
  LOAD_TEST_USERS     optional, a file of logins, one per line, # for a
                      comment. The Locust users take them in turn. Without
                      it every Locust user is Administrator, who skips every
                      permission check, and so every permission query
  LOAD_TEST_PASSWORD  the password of those logins, else ADMIN_PASSWORD
"""

import itertools
import json
import os
import re

import gevent
from locust import HttpUser
from locust.exception import StopUser

CSRF_TOKEN = re.compile(r'csrf_token\s*=\s*"([^"]+)"')


def _logins():
    password = os.environ.get("LOAD_TEST_PASSWORD") or os.environ.get("ADMIN_PASSWORD", "")
    path = os.environ.get("LOAD_TEST_USERS")
    if not path:
        return [("Administrator", password)]
    with open(path, encoding="utf-8") as users:
        emails = [line.strip() for line in users if line.strip() and not line.lstrip().startswith("#")]
    if not emails:
        raise ValueError(f"LOAD_TEST_USERS: no login in {path}")
    return [(email, password) for email in emails]


LOGINS = itertools.cycle(_logins())


class FrappeUser(HttpUser):
    """Log in on start, keep the session cookie and the CSRF token."""

    abstract = True

    def on_start(self):
        self.client.headers["X-Frappe-Site-Name"] = os.environ["LOAD_TEST_SITE"]
        self.email, password = next(LOGINS)
        with self.client.post(
            "/api/method/login",
            data={"usr": self.email, "pwd": password},
            name="login",
            catch_response=True,
        ) as response:
            failed = response.status_code != 200
            if failed:
                response.failure(f"{self.email}: HTTP {response.status_code}, check the password")
        # A login that fails once fails for every user, and each retry counts
        # towards Frappe's lockout: stop the whole run. Two seconds later:
        # Locust rewrites its CSV every second and not on quitting, so a run
        # stopped at once would not record this failure.
        if failed:
            gevent.spawn_later(2, self.environment.runner.quit)
            raise StopUser()
        self.load_desk()

    def load_desk(self):
        """GET /app, the desk's boot, and take the CSRF token from it."""
        with self.client.get("/app", name="desk boot", catch_response=True) as response:
            token = CSRF_TOKEN.search(response.text or "")
            if token:
                self.client.headers["X-Frappe-CSRF-Token"] = token.group(1)
            else:
                response.failure("no CSRF token in /app")

    def call(self, method, label=None, http="POST", check=None, **params):
        """Call a whitelisted method and return its `message`.

        A list or dict argument is sent as JSON, as the desk sends it. The
        request is named LABEL, else the method, so that Locust groups the
        calls. It fails on an HTTP error, on a Frappe exception in the body,
        and when CHECK, given the message, returns a reason: the way to catch
        an answer sent with HTTP 200 that is not one.
        """
        data = {key: json.dumps(value) if isinstance(value, (dict, list)) else value for key, value in params.items()}
        sent = {"params": data} if http == "GET" else {"data": data}
        message = None
        with self.client.request(
            http,
            f"/api/method/{method}",
            name=label or method,
            headers={"Accept": "application/json"},
            catch_response=True,
            **sent,
        ) as response:
            try:
                body = response.json()
            except ValueError:
                body = {}
            message = body.get("message") if isinstance(body, dict) else None
            if response.status_code >= 400 or (isinstance(body, dict) and "exc_type" in body):
                response.failure(f"HTTP {response.status_code} {body.get('exc_type', '') if isinstance(body, dict) else ''}")
            elif check and (reason := check(message)):
                response.failure(reason)
        return message
