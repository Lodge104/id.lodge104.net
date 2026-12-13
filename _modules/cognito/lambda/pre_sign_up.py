"""Cognito pre sign-up trigger: only let one Slack workspace sign in.

Cognito invokes this on a federated user's first sign-in, just before it
creates the user profile. Raising an exception blocks the sign-in.

The team ID comes from the Slack ID token claim https://slack.com/team_id,
which the user pool maps to the custom:slack_team_id attribute. Cognito has
already verified the token signature and issuer, so the value is trustworthy.
"""

import os

ALLOWED_TEAM_ID = os.environ["ALLOWED_SLACK_TEAM_ID"]


def handler(event, context):
    # Local users created by an admin are not subject to the Slack check.
    if event.get("triggerSource") != "PreSignUp_ExternalProvider":
        return event

    team_id = event["request"]["userAttributes"].get("custom:slack_team_id")

    if team_id != ALLOWED_TEAM_ID:
        # Don't echo either value back to the user.
        print(f"Rejected federated sign-in for {event.get('userName')}: workspace not allowed")
        raise Exception("Sign-in is restricted to the Lodge104 Slack workspace.")

    return event
