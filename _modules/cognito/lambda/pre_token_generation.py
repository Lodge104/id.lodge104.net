"""Cognito pre token generation trigger: add the Slack handle as a claim.

Slack's OIDC userInfo does not expose the user's @handle, so on each token
issue this looks it up via the Slack Web API (users.info) using a bot token
with the users:read scope, caches it on the user as custom:slack_handle, and
adds it to the ID token as the `slack_handle` claim (plus `slack_user_id`).

The Slack user ID comes from the user's `identities` attribute, which Cognito
populates for federated users. Slack lookup failures never block sign-in:
the last cached handle is used, or the claim is omitted.
"""

import json
import os
import urllib.parse
import urllib.request

import boto3

SECRET_ID = os.environ["SLACK_BOT_SECRET_ID"]

_secrets = boto3.client("secretsmanager")
_cognito = boto3.client("cognito-idp")
_bot_token = None


def _get_bot_token():
    global _bot_token
    if _bot_token is None:
        value = _secrets.get_secret_value(SecretId=SECRET_ID)["SecretString"]
        _bot_token = json.loads(value)["bot_token"]
    return _bot_token


def _slack_user_id(user_attributes):
    try:
        identities = json.loads(user_attributes.get("identities", "[]"))
    except (TypeError, ValueError):
        return None
    for identity in identities:
        if identity.get("providerName") == "Slack" and identity.get("userId"):
            return identity["userId"]
    return None


def _fetch_handle(user_id):
    query = urllib.parse.urlencode({"user": user_id})
    request = urllib.request.Request(
        f"https://slack.com/api/users.info?{query}",
        headers={"Authorization": f"Bearer {_get_bot_token()}"},
    )
    with urllib.request.urlopen(request, timeout=3) as response:
        data = json.load(response)
    if not data.get("ok"):
        raise RuntimeError(f"Slack users.info failed: {data.get('error')}")
    return data.get("user", {}).get("name")


def handler(event, context):
    attributes = event.get("request", {}).get("userAttributes", {})
    user_id = _slack_user_id(attributes)
    if user_id is None:
        return event

    handle = attributes.get("custom:slack_handle")
    try:
        fetched = _fetch_handle(user_id)
        if fetched and fetched != handle:
            _cognito.admin_update_user_attributes(
                UserPoolId=event["userPoolId"],
                Username=event["userName"],
                UserAttributes=[{"Name": "custom:slack_handle", "Value": fetched}],
            )
            handle = fetched
    except Exception as error:
        # Sign-in must not fail because Slack is unreachable or unconfigured.
        print(f"Could not refresh Slack handle for {user_id}: {error}")

    if handle:
        event["response"]["claimsOverrideDetails"] = {
            "claimsToAddOrOverride": {
                "slack_handle": handle,
                "slack_user_id": user_id,
            }
        }

    return event