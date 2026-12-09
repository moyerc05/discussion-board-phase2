import json
from unittest.mock import MagicMock, patch

import pytest

from discussion_board.settings import ensure_settings


LOCAL_ENV = {
    "MYSQL_HOST": "127.0.0.1",
    "MYSQL_PORT": "3306",
    "MYSQL_DATABASE": "discussion_board",
    "MYSQL_USER": "discussion_app",
    "MYSQL_PASSWORD": "local_password",
}


def test_ensure_settings_uses_password_from_env():
    env = {**LOCAL_ENV}
    with patch.dict("os.environ", env, clear=True):
        with patch("discussion_board.settings.load_dotenv"):
            settings = ensure_settings()

    assert settings["MYSQL_HOST"] == "127.0.0.1"
    assert settings["MYSQL_PORT"] == "3306"
    assert settings["MYSQL_DATABASE"] == "discussion_board"
    assert settings["MYSQL_USER"] == "discussion_app"
    assert settings["MYSQL_PASSWORD"] == "local_password"


def test_ensure_settings_requires_password_without_secret():
    env = {k: v for k, v in LOCAL_ENV.items() if k != "MYSQL_PASSWORD"}
    with patch.dict("os.environ", env, clear=True):
        with patch("discussion_board.settings.load_dotenv"):
            with pytest.raises(RuntimeError, match="MYSQL_PASSWORD"):
                ensure_settings()


def test_ensure_settings_loads_password_from_secrets_manager():
    env = {
        "MYSQL_HOST": "db.example.amazonaws.com",
        "MYSQL_PORT": "3306",
        "MYSQL_DATABASE": "discussion_board",
        "MYSQL_USER": "admin",
        "MYSQL_SECRET_ARN": "arn:aws:secretsmanager:us-east-1:123:secret:db",
    }
    client = MagicMock()
    client.get_secret_value.return_value = {
        "SecretString": json.dumps({"username": "admin", "password": "from-secret"}),
    }

    with patch.dict("os.environ", env, clear=True):
        with patch("discussion_board.settings.load_dotenv"):
            with patch(
                "discussion_board.settings.boto3.client",
                return_value=client,
            ) as boto_client:
                settings = ensure_settings()

    boto_client.assert_called_once_with("secretsmanager", region_name="us-east-1")
    client.get_secret_value.assert_called_once_with(
        SecretId="arn:aws:secretsmanager:us-east-1:123:secret:db"
    )
    assert settings["MYSQL_PASSWORD"] == "from-secret"
    assert settings["MYSQL_HOST"] == "db.example.amazonaws.com"


def test_ensure_settings_rejects_non_integer_port():
    env = {**LOCAL_ENV, "MYSQL_PORT": "abc"}
    with patch.dict("os.environ", env, clear=True):
        with patch("discussion_board.settings.load_dotenv"):
            with pytest.raises(RuntimeError, match="MYSQL_PORT must be an integer"):
                ensure_settings()
