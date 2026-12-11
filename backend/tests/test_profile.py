import pytest
from httpx import AsyncClient


async def get_auth_token(client: AsyncClient, email: str = "profile.user@example.com") -> str:
    """Helper to create and log in a user, returning access token."""
    await client.post(
        "/api/v1/auth/register",
        json={"email": email, "password": "Password123!", "full_name": "Profile User"}
    )
    login_res = await client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": "Password123!"}
    )
    return login_res.json()["access_token"]


@pytest.mark.asyncio
async def test_create_and_get_profile(client: AsyncClient):
    """Test creating a profile and retrieving it via /profile/me."""
    token = await get_auth_token(client, "create.profile@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    # Verify profile does not exist yet
    get_before = await client.get("/api/v1/profile/me", headers=headers)
    assert get_before.status_code == 404

    # Create profile
    profile_data = {
        "age": 25,
        "gender": "Female",
        "height_cm": 165.0,
        "weight_kg": 58.0,
        "skin_type": "Combination",
        "allergies": "Fragrance, Benzoyl Peroxide"
    }
    create_res = await client.post("/api/v1/profile", json=profile_data, headers=headers)
    assert create_res.status_code == 201
    created = create_res.json()
    assert created["age"] == 25
    assert created["skin_type"] == "Combination"
    assert created["allergies"] == "Fragrance, Benzoyl Peroxide"

    # Verify /profile/me returns it
    get_after = await client.get("/api/v1/profile/me", headers=headers)
    assert get_after.status_code == 200
    assert get_after.json()["id"] == created["id"]

    # Verify /auth/me now reflects profile_completed=True
    me_res = await client.get("/api/v1/auth/me", headers=headers)
    assert me_res.status_code == 200
    assert me_res.json()["profile_completed"] is True


@pytest.mark.asyncio
async def test_update_profile(client: AsyncClient):
    """Test modifying existing profile attributes via PUT."""
    token = await get_auth_token(client, "update.profile@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    # Create initial
    await client.post(
        "/api/v1/profile",
        json={
            "age": 30,
            "gender": "Male",
            "height_cm": 180.0,
            "weight_kg": 75.0,
            "skin_type": "Oily",
            "allergies": None
        },
        headers=headers
    )

    # Update skin type and weight
    update_data = {
        "weight_kg": 73.5,
        "skin_type": "Normal",
        "allergies": "Aspirin"
    }
    update_res = await client.put("/api/v1/profile/me", json=update_data, headers=headers)
    assert update_res.status_code == 200
    updated = update_res.json()
    assert updated["weight_kg"] == 73.5
    assert updated["skin_type"] == "Normal"
    assert updated["allergies"] == "Aspirin"
    # Unchanged fields remain intact
    assert updated["age"] == 30


@pytest.mark.asyncio
async def test_profile_validation_constraints(client: AsyncClient):
    """Test Pydantic rejects invalid biological values (e.g. negative age, extreme height)."""
    token = await get_auth_token(client, "validation.user@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    # Negative age
    res1 = await client.post(
        "/api/v1/profile",
        json={
            "age": -5,
            "gender": "Female",
            "height_cm": 165.0,
            "weight_kg": 55.0,
            "skin_type": "Oily"
        },
        headers=headers
    )
    assert res1.status_code == 422  # Unprocessable Entity

