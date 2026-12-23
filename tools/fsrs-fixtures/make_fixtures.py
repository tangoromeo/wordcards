#!/usr/bin/env python3
"""Эталон для теста FSRS: 50 последовательностей оценок через py-fsrs.

    pip install fsrs==6.3.4
    python3 tools/fsrs-fixtures/make_fixtures.py > HebrewCardsKitTests/Resources/fsrs.json

Оценки только Again (1) и Good (3): других в приложении нет.
"""
import json
import random
import sys
from datetime import datetime, timedelta, timezone

from fsrs import Card, Rating, Scheduler

random.seed(20261223)
scheduler = Scheduler(enable_fuzzing=False)
sequences = []
for _ in range(50):
    card, now, steps = Card(), datetime(2026, 1, 1, 9, tzinfo=timezone.utc), []
    for _ in range(random.randint(5, 20)):
        elapsed = (now - card.last_review).days if card.last_review else 0
        rating = random.choices([Rating.Again, Rating.Good], [1, 3])[0]
        card, _ = scheduler.review_card(card, rating, now)
        steps.append({"rating": int(rating), "elapsedDays": elapsed, "phase": card.state.name.lower(),
                      "step": card.step, "stability": card.stability, "difficulty": card.difficulty,
                      "intervalSeconds": int((card.due - now).total_seconds())})
        # Повторение раньше срока, в срок и с опозданием, в том числе в тот же день.
        wait = card.due - now
        now += random.choice([wait, wait, wait * 0.5, wait * 1.7, timedelta(minutes=30), timedelta(days=60)])
    sequences.append(steps)
json.dump(sequences, sys.stdout, indent=1)
