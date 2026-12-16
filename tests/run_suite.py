#!/usr/bin/env python3
"""Run the Python regression suite in fast, slow, or complete mode."""

import argparse
import sys
import unittest
from pathlib import Path


SLOW_PREFIXES = (
    "test_install_",
    "test_link_install_",
    "test_copy_install_",
    "test_standard_profile_",
    "test_named_agents_",
    "test_init_project_",
    "test_git_hooks_",
    "test_launch_",
    "test_worktree_",
    "test_third_party_bootstrap_",
    "test_third_party_links_",
    "test_orca_",
    "test_helper_",
    "test_send_msg_",
    "test_multiple_execution_units_",
    "test_role_path_deny_",
    "test_budget_ratchet_",
    "test_a19_",
    "test_behavior_evals_",
    "test_a11_",
)


def is_slow(test_id):
    name = test_id.rsplit(".", 1)[-1]
    return name.startswith(SLOW_PREFIXES)


def filtered(suite, mode):
    selected = unittest.TestSuite()
    for test in suite:
        if isinstance(test, unittest.TestSuite):
            selected.addTest(filtered(test, mode))
            continue
        slow = is_slow(test.id())
        if mode == "all" or (mode == "slow") == slow:
            selected.addTest(test)
    return selected


def main():
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--fast", action="store_const", const="fast", dest="mode")
    group.add_argument("--slow", action="store_const", const="slow", dest="mode")
    group.add_argument("--all", action="store_const", const="all", dest="mode")
    parser.set_defaults(mode="all")
    args = parser.parse_args()

    root = Path(__file__).resolve().parent
    suite = unittest.defaultTestLoader.discover(str(root), pattern="test_*.py")
    selected = filtered(suite, args.mode)
    result = unittest.TextTestRunner(verbosity=2).run(selected)
    return 0 if result.wasSuccessful() else 1


if __name__ == "__main__":
    sys.exit(main())
