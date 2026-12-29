"""API tests with a fake LLM, so no Ollama is needed."""
import random

import pytest
from fastapi.testclient import TestClient

from app.generator import LLMSentenceGenerator
from app.llm.base import LLMError
from app.main import app, get_service
from app.selector import RandomSelector
from app.service import PracticeService
from app.store import JsonWordStore, MemoryWordStore
from app.words import parse_words


class FakeLLM:
    """Returns scripted outputs in order; repeats the last one."""
    name = "fake"

    def __init__(self, outputs):
        self.outputs = list(outputs)
        self.calls = 0

    def complete_json(self, system, user, schema):
        out = self.outputs[min(self.calls, len(self.outputs) - 1)]
        self.calls += 1
        if isinstance(out, Exception):
            raise out
        return out


def make_client(words, llm_outputs, max_retries=3):
    llm = FakeLLM(llm_outputs)
    service = PracticeService(
        store=MemoryWordStore(words),
        selector=RandomSelector(rng=random.Random(0)),
        generator=LLMSentenceGenerator(llm, max_retries=max_retries),
    )
    app.dependency_overrides[get_service] = lambda: service
    return TestClient(app), llm


@pytest.fixture(autouse=True)
def _reset_overrides():
    yield
    app.dependency_overrides.clear()


def test_parse_words_handles_mixed_separators():
    assert parse_words("学校, 喜欢，朋友、学校\n 老师 ,,") == ["学校", "喜欢", "朋友", "老师"]


def test_words_roundtrip_normalizes():
    client, _ = make_client([], [{}])
    r = client.put("/words", json={"words": ["学校，喜欢", " 朋友 ", "学校", ""]})
    assert r.status_code == 200
    assert r.json() == {"words": ["学校", "喜欢", "朋友"]}
    assert client.get("/words").json() == {"words": ["学校", "喜欢", "朋友"]}


def test_sentence_with_empty_list_is_409():
    client, _ = make_client([], [{}])
    r = client.get("/sentence")
    assert r.status_code == 409
    assert "empty" in r.json()["detail"]


def test_sentence_returns_practice_item():
    client, _ = make_client(["学校"], [{"chinese": "我去学校。", "english": "I go to school."}])
    r = client.get("/sentence")
    assert r.status_code == 200
    body = r.json()
    assert body["chinese"] == "我去学校。"
    assert body["english"] == "I go to school."
    assert body["target_words"] == ["学校"]
    assert body["id"]
    assert body["meta"]["model"] == "fake"


def test_retries_when_target_word_missing():
    client, llm = make_client(["学校"], [
        {"chinese": "我很好。", "english": "I'm fine."},
        {"chinese": "学校很大。", "english": "The school is big."},
    ])
    r = client.get("/sentence")
    assert r.status_code == 200
    assert r.json()["chinese"] == "学校很大。"
    assert r.json()["meta"]["attempts"] == 2
    assert llm.calls == 2


def test_gives_up_after_max_retries_with_503():
    client, llm = make_client(["学校"], [{"chinese": "我很好。", "english": "I'm fine."}], max_retries=2)
    r = client.get("/sentence")
    assert r.status_code == 503
    assert llm.calls == 2


def test_llm_unreachable_is_503_without_retry():
    client, llm = make_client(["学校"], [LLMError("connection refused")])
    r = client.get("/sentence")
    assert r.status_code == 503
    assert "connection refused" in r.json()["detail"]
    assert llm.calls == 1


def test_json_store_persists(tmp_path):
    path = tmp_path / "sub" / "words.json"
    JsonWordStore(path).set_words(["学校", "喜欢"])
    assert JsonWordStore(path).get_words() == ["学校", "喜欢"]
    assert "学校" in path.read_text(encoding="utf-8")  # stored as readable UTF-8


@pytest.mark.parametrize("bad", [
    {"chinese": "is朋友吗？", "english": "Are you a friend?"},          # Latin in chinese
    {"chinese": "你是朋友吗？", "english": "你是朋友吗？ (Friend?)"},    # Han in english
    {"chinese": "朋友！", "english": "Friend!"},                          # too short
    {"chinese": "你是我的朋友吗？", "english": "？"},                     # no English words
])
def test_rejects_wrong_language_output(bad):
    good = {"chinese": "你是我的朋友吗？", "english": "Are you my friend?"}
    client, llm = make_client(["朋友"], [bad, good])
    r = client.get("/sentence")
    assert r.status_code == 200
    assert r.json()["chinese"] == good["chinese"]
    assert llm.calls == 2
