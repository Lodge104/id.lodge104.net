"""Scheduled one-way sync of Slack usergroups into Cognito user pool groups.

Slack is the source of truth for every group this Lambda manages:

* A Cognito group is created for each Slack usergroup, named by its handle
  (e.g. ``docs``). It is tagged with MANAGED_DESCRIPTION so the sync can tell
  its own groups apart from manually created ones (e.g. the ``docs`` group
  managed by Terraform) and never touches those.
* Members of the usergroup are added to the Cognito group, but only if they
  already exist in the pool (matched by the Slack user ID in their
  ``identities`` attribute). Users who haven't signed in yet are skipped and
  picked up by a later run, after their first sign-in.
* Users are removed from the Cognito group when they leave the usergroup.
* Cognito groups whose usergroup no longer exists in Slack are deleted.

The bot token (xoxb-...) comes from the same secret as the pre token
generation Lambda and needs the ``usergroups:read`` scope in addition to
``users:read``.
"""

import json
import os
import urllib.request

import boto3

SECRET_ID = os.environ["SLACK_BOT_SECRET_ID"]
USER_POOL_ID = os.environ["USER_POOL_ID"]
MANAGED_DESCRIPTION = "Managed by Slack usergroup sync - do not edit"

_secrets = boto3.client("secretsmanager")
_cognito = boto3.client("cognito-idp")
_bot_token = None


def _get_bot_token():
    global _bot_token
    if _bot_token is None:
        value = _secrets.get_secret_value(SecretId=SECRET_ID)["SecretString"]
        _bot_token = json.loads(value)["bot_token"]
    return _bot_token


def _slack_get(method, params=None):
    url = f"https://slack.com/api/{method}"
    if params:
        from urllib.parse import urlencode
        url += "?" + urlencode(params)
    request = urllib.request.Request(
        url, headers={"Authorization": f"Bearer {_get_bot_token()}"}
    )
    with urllib.request.urlopen(request, timeout=10) as response:
        data = json.load(response)
    if not data.get("ok"):
        raise RuntimeError(f"Slack {method} failed: {data.get('error')}")
    return data


def _list_usergroups():
    """Return {handle: set(slack user IDs)} for active usergroups."""
    data = _slack_get(
        "usergroups.list",
        {"include_users": "true", "include_disabled": "false"},
    )
    groups = {}
    for group in data.get("usergroups", []):
        if group.get("date_delete", 0):
            continue
        groups[group["handle"]] = set(group.get("users", []))
    return groups


def _list_pool_users():
    """Return {Slack user ID: Cognito username} for federated Slack users."""
    users = {}
    paginator = _cognito.get_paginator("list_users")
    for page in paginator.paginate(UserPoolId=USER_POOL_ID):
        for user in page["Users"]:
            for attr in user["Attributes"]:
                if attr["Name"] != "identities":
                    continue
                try:
                    identities = json.loads(attr["Value"])
                except (TypeError, ValueError):
                    continue
                for identity in identities:
                    if identity.get("providerName") == "Slack" and identity.get("userId"):
                        users[identity["userId"]] = user["Username"]
    return users


def _list_managed_groups():
    """Return {group name: description} for groups owned by this sync."""
    groups = {}
    paginator = _cognito.get_paginator("list_groups")
    for page in paginator.paginate(UserPoolId=USER_POOL_ID):
        for group in page["Groups"]:
            if group.get("Description") == MANAGED_DESCRIPTION:
                groups[group["GroupName"]] = group
    return groups


def _list_group_members(group_name):
    members = set()
    paginator = _cognito.get_paginator("list_users_in_group")
    for page in paginator.paginate(UserPoolId=USER_POOL_ID, GroupName=group_name):
        members.update(user["Username"] for user in page["Users"])
    return members


def handler(event, context):
    usergroups = _list_usergroups()
    pool_users = _list_pool_users()
    managed_groups = _list_managed_groups()

    for handle, slack_members in usergroups.items():
        desired_members = {
            pool_users[user_id] for user_id in slack_members if user_id in pool_users
        }

        if handle not in managed_groups:
            _cognito.create_group(
                UserPoolId=USER_POOL_ID,
                GroupName=handle,
                Description=MANAGED_DESCRIPTION,
            )
            current_members = set()
        else:
            current_members = _list_group_members(handle)

        for username in sorted(desired_members - current_members):
            _cognito.admin_add_user_to_group(
                UserPoolId=USER_POOL_ID, GroupName=handle, Username=username
            )
            print(f"Added {username} to {handle}")

        for username in sorted(current_members - desired_members):
            _cognito.admin_remove_user_from_group(
                UserPoolId=USER_POOL_ID, GroupName=handle, Username=username
            )
            print(f"Removed {username} from {handle}")

    for handle in sorted(set(managed_groups) - set(usergroups)):
        _cognito.delete_group(UserPoolId=USER_POOL_ID, GroupName=handle)
        print(f"Deleted orphaned group {handle}")

    return {
        "usergroups": len(usergroups),
        "pool_users": len(pool_users),
    }