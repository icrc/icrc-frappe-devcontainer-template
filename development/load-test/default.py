"""The default scenario: what the desk does most, on DocTypes every Frappe site
has. A starting point, and a check that the server answers under load before
a project writes its own scenario.

  LOAD_TEST_DOCTYPES  the DocTypes, comma-separated. Default User,ToDo
"""

import os
import random
import string

from frappe_user import FrappeUser
from locust import between, task

DOCTYPES = [name.strip() for name in os.environ.get("LOAD_TEST_DOCTYPES", "User,ToDo").split(",") if name.strip()]


def names_of(rows):
    """The names in a reportview.get answer, compressed or not."""
    if isinstance(rows, dict):
        return [row[0] for row in rows.get("values", [])]
    return [row["name"] for row in rows or [] if isinstance(row, dict)]


class DeskUser(FrappeUser):
    wait_time = between(1, 5)

    def on_start(self):
        super().on_start()
        self.names = {}

    @task(1)
    def boot(self):
        self.load_desk()

    @task(4)
    def list_view(self):
        doctype = random.choice(DOCTYPES)
        rows = self.call(
            "frappe.desk.reportview.get",
            label=f"list {doctype}",
            doctype=doctype,
            fields=["name"],
            order_by="modified desc",
            start=0,
            page_length=20,
        )
        self.names[doctype] = names_of(rows)

    @task(2)
    def count(self):
        doctype = random.choice(DOCTYPES)
        self.call("frappe.desk.reportview.get_count", label=f"count {doctype}", doctype=doctype, filters=[])

    @task(2)
    def link_search(self):
        doctype = random.choice(DOCTYPES)
        self.call(
            "frappe.desk.search.search_link",
            label=f"search {doctype}",
            doctype=doctype,
            txt=random.choice(string.ascii_lowercase),
            page_length=10,
        )

    @task(3)
    def form(self):
        doctype = random.choice(DOCTYPES)
        names = self.names.get(doctype)
        if not names:
            return
        self.call(
            "frappe.desk.form.load.getdoc",
            label=f"form {doctype}",
            http="GET",
            doctype=doctype,
            name=random.choice(names),
        )
