def test_next_returns_item_with_targets_and_intervals(env):
    e = env()
    r = e.client.get("/next")
    assert r.status_code == 200
    body = r.json()
    item = body["item"]
    assert item["chinese"] == "我。" and item["target_words"] == ["我"]
    assert item["targets"][0] == {"word": "我", "pinyin": "wǒ", "meaning": "I; me", "level": 1, "is_new": True}
    assert set(item["grade_intervals"]) == {"1", "2", "3", "4"}
    assert body["today"]["total"] == 3 and body["today"]["done"] == 0


def test_review_updates_card_and_today(env):
    e = env()
    item = e.client.get("/next").json()["item"]
    r = e.client.post("/reviews", json={"item_id": item["id"], "grade": 3})
    assert r.status_code == 200
    body = r.json()
    assert body["cards"][0]["word"] == "我"
    assert body["cards"][0]["interval_days"] == item["grade_intervals"]["3"]
    assert body["today"]["done"] == 1
    assert e.store.get_card("我").reps == 1


def test_double_grade_is_409_and_unknown_is_404(env):
    e = env()
    item = e.client.get("/next").json()["item"]
    assert e.client.post("/reviews", json={"item_id": item["id"], "grade": 3}).status_code == 200
    assert e.client.post("/reviews", json={"item_id": item["id"], "grade": 3}).status_code == 409
    assert e.client.post("/reviews", json={"item_id": "nope", "grade": 3}).status_code == 404
    assert e.client.post("/reviews", json={"item_id": item["id"], "grade": 5}).status_code == 422


def test_finished_day_returns_null_item_then_extra(env):
    e = env(new_per_day=1)
    item = e.client.get("/next").json()["item"]
    e.client.post("/reviews", json={"item_id": item["id"], "grade": 4})
    body = e.client.get("/next").json()
    assert body["item"] is None and body["today"]["finished"] is True
    assert e.client.get("/next?extra=true").json()["item"]["target_words"] == ["我"]


def test_settings_roundtrip_and_validation(env):
    e = env()
    assert e.client.get("/settings").json() == {"new_per_day": 3, "start_level": 1, "sentence_source": "tatoeba"}
    assert e.client.put("/settings", json={"new_per_day": 15, "start_level": 2}).json() == {
        "new_per_day": 15, "start_level": 2, "sentence_source": "tatoeba"}   # older apps don't send the source
    assert e.client.get("/today").json()["new_per_day"] == 15
    assert e.client.put("/settings", json={"new_per_day": 0, "start_level": 1}).status_code == 422


def test_llm_down_is_503(env):
    from app.llm.base import LLMError
    e = env([LLMError("connection refused")])
    r = e.client.get("/next")
    assert r.status_code == 503 and "connection refused" in r.json()["detail"]


def test_second_sentence_may_use_first_words_characters(env):
    e = env()
    first = e.client.get("/next").json()["item"]
    e.client.post("/reviews", json={"item_id": first["id"], "grade": 3})
    e.client.get("/next")
    prompt = e.llm.calls[-1][1]
    known_line = prompt.split("KNOWN WORDS (use nothing else):\n")[1].split("\n")[0]
    assert known_line == "我、你"


def test_sqlite_store_roundtrip(tmp_path):
    from datetime import datetime, timezone
    from app.models import PracticeItem, StudySettings
    from app.srs.models import Card
    from app.store import SqliteStore
    s = SqliteStore(tmp_path / "p.db")
    now = datetime(2027, 1, 5, tzinfo=timezone.utc)
    s.save_card(Card("我", 1, 3.1, 5.0, now, now, 1, 0, now))
    assert SqliteStore(tmp_path / "p.db").get_card("我") == Card("我", 1, 3.1, 5.0, now, now, 1, 0, now)
    s.save_item(PracticeItem(id="a", english="x", chinese="我。", target_words=["我"]))
    s.mark_graded("a")
    assert s.get_item("a")[1] is True and s.recent_items(5)[0].id == "a"
    assert [(i.id, g) for i, g in s.all_items()] == [("a", True)]
    from app.srs.models import ReviewLog
    log = ReviewLog("我", "a", 3, now, None, None, None, None, 3.1, 5.0)
    s.add_review(log)
    assert s.all_reviews() == [log]
    assert s.save_settings(StudySettings(new_per_day=7)) == s.get_settings()


def test_too_few_known_words_skips_the_llm(env):
    e = env(min_known_words=20)
    item = e.client.get("/next").json()["item"]
    assert item["meta"]["generator"] == "word_only" and item["chinese"] == "我" and item["english"] == "I; me"
    assert e.llm.calls == []


def test_export_has_everything(env):
    e = env()
    first = e.client.get("/next").json()["item"]
    e.client.post("/reviews", json={"item_id": first["id"], "grade": 3})
    e.client.get("/next")   # generated, not graded
    body = e.client.get("/export").json()
    assert body["format"] == "hanzi-practice-progress" and body["version"] == 1
    assert body["settings"] == {"new_per_day": 3, "start_level": 1, "sentence_source": "tatoeba"}
    assert [c["word"] for c in body["cards"]] == ["我"]
    assert body["cards"][0]["stability"] > 0 and body["cards"][0]["due"]
    assert [(r["word"], r["grade"]) for r in body["reviews"]] == [("我", 3)]
    assert [(x["item"]["id"] == first["id"], x["graded"]) for x in body["items"]] == [(True, True), (False, False)]
    assert body["today"]["done"] == 1


def test_next_item_has_pinyin(env):
    e = env([{"chinese": "我是老师。", "english": "I am a teacher.", "pattern_used": False}])
    e.client.put("/settings", json={"new_per_day": 3, "start_level": 2})   # HSK 1 known, first word 老师
    item = e.client.get("/next").json()["item"]
    assert item["chinese"] == "我是老师。" and item["pinyin"] == "Wǒ shì lǎoshī."
    e.client.put("/settings", json={"new_per_day": 3, "start_level": 1})
    e2 = env(sentences_from_level=2)                                        # word prompts get pinyin too
    assert e2.client.get("/next").json()["item"]["pinyin"] == "Wǒ"


def test_progress_per_level(env):
    from app.srs.models import Card
    e = env()
    e.store.save_card(Card("我", 1, stability=40.0, difficulty=5.0, due=e.clock(), reps=3))   # well learned
    e.store.save_card(Card("你", 1, stability=2.0, difficulty=5.0, due=e.clock(), reps=1))    # learning
    e.store.save_card(Card("老师", 2))                                                          # introduced, not yet reviewed
    body = e.client.get("/progress").json()
    assert body["learned_days"] == 21
    assert body["levels"] == [
        {"level": 1, "total": 5, "started": 2, "learned": 1, "skipped": False},
        {"level": 2, "total": 2, "started": 1, "learned": 0, "skipped": False},
        {"level": 3, "total": 1, "started": 0, "learned": 0, "skipped": False},
    ]
    e.client.put("/settings", json={"new_per_day": 3, "start_level": 2})
    assert [l["skipped"] for l in e.client.get("/progress").json()["levels"]] == [True, False, False]
