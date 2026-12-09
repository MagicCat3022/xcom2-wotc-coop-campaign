"""The lab's pytest hooks, options and fixtures (coopkit.labplugin): the session's build pin, `play`, --rerun, --tier,
the end lines."""
from coopkit.labplugin import (  # noqa: F401  (pytest finds these in this module)
    lab_pin, lab_sources, play, pytest_addoption, pytest_collection_modifyitems, pytest_configure,
    pytest_configure_node, pytest_report_teststatus, pytest_runtest_makereport, pytest_unconfigure,
)
