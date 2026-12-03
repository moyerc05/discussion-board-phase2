
"""Load and validate database configuration."""

import json
import os

import boto3
from dotenv import load_dotenv


AWS_REGION = "us-east-1"

REQUIRED_SETTINGS = (
    "MYSQL_HOST",
    "MYSQL_PORT",
    "MYSQL_DATABASE",
    "MYSQL_USER",
)


def _password_from_secret(secret_arn: str) -> str:
    """Load the MySQL password from Secrets Manager."""
    try:
        client = boto3.client("secretsmanager", region_name=AWS_REGION)
        response = client.get_secret_value(SecretId=secret_arn)
        payload = json.loads(response["SecretString"])
    except Exception as exc:
        raise RuntimeError(
            f"Could not load MYSQL_PASSWORD from Secrets Manager: {exc}"
        ) from exc

    password = payload.get("password")
    if not password:
        raise RuntimeError(
            "Secrets Manager secret is missing a 'password' field."
        )
    return password


def ensure_settings() -> dict[str, str]:
    """Load required settings from the environment, .env, or Secrets Manager.

    Local development uses MYSQL_PASSWORD from .env. Production sets
    MYSQL_SECRET_ARN and loads the password from Secrets Manager with
    the instance role.
    """
    load_dotenv()

    missing = [
        name for name in REQUIRED_SETTINGS
        if not os.environ.get(name)
    ]
    if missing:
        raise RuntimeError(
            "Missing required settings in the environment / .env: "
            + ", ".join(missing)
        )

    settings = {
        name: os.environ[name]
        for name in REQUIRED_SETTINGS
    }

    secret_arn = os.environ.get("MYSQL_SECRET_ARN")
    if secret_arn:
        settings["MYSQL_PASSWORD"] = _password_from_secret(secret_arn)
    else:
        password = os.environ.get("MYSQL_PASSWORD")
        if not password:
            raise RuntimeError(
                "Missing required settings in the environment / .env: "
                "MYSQL_PASSWORD"
            )
        settings["MYSQL_PASSWORD"] = password

    try:
        port = int(settings["MYSQL_PORT"])
    except ValueError as exc:
        raise RuntimeError("MYSQL_PORT must be an integer.") from exc

    if not 1 <= port <= 65535:
        raise RuntimeError("MYSQL_PORT must be between 1 and 65535.")

    settings["MYSQL_PORT"] = str(port)
    return settings
