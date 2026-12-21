import pytest
from fastapi.testclient import TestClient
from sqlalchemy.orm import sessionmaker

from app.config import Settings
from app.database import Base
from app.main import create_app
from app.seed import DEMO_PASSWORDS, seed_demo


@pytest.fixture()
def seeded(tmp_path):
    settings = Settings(database_url=f"sqlite:///{tmp_path}/test.db",
                        jwt_secret="test-secret-key-for-tests-only-123456",
                        document_storage_dir=str(tmp_path / "documents"))
    app = create_app(settings)
    Base.metadata.create_all(app.state.engine)
    with sessionmaker(bind=app.state.engine)() as db:
        info = seed_demo(db)
    client = TestClient(app)
    return client, info, settings


def login(client, university_id, role):
    response = client.post("/auth/login", json={
        "identifier": university_id, "password": DEMO_PASSWORDS[role]})
    assert response.status_code == 200, response.text
    return {"Authorization": f"Bearer {response.json()['access_token']}"}


@pytest.fixture()
def admin_headers(seeded):
    return login(seeded[0], "ADMIN001", "admin")


@pytest.fixture()
def lecturer_headers(seeded):
    return login(seeded[0], "LEC001", "lecturer")


@pytest.fixture()
def student_headers(seeded):
    return login(seeded[0], "STU001", "student")


@pytest.fixture()
def finance_headers(seeded):
    return login(seeded[0], "FIN001", "finance")
