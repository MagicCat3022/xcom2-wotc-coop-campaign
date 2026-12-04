"""The lab's pytest hooks, options and fixtures (coopkit.labplugin): `play`, --rerun, --tier, the end lines."""
from coopkit.labplugin import (  # noqa: F401  (pytest finds these in this module)
    lab_build_id, lab_code_hash, lab_sources, mod_package, play, pytest_addoption, pytest_collection_modifyitems,
    pytest_configure, pytest_report_teststatus, pytest_runtest_makereport,
)
