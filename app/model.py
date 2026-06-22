"""A tiny, self-contained sentiment classifier.

Trains a TF-IDF + logistic-regression pipeline at import time on a small
built-in corpus, so there is no model artifact to ship or mount. This keeps
the project focused on the *platform* (serving, packaging, scheduling,
observability) rather than the ML itself.
"""

from __future__ import annotations

from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.pipeline import Pipeline

MODEL_VERSION = "tiny-tfidf-logreg-v1"

_TRAIN: list[tuple[str, str]] = [
    ("i love this", "positive"),
    ("this is great", "positive"),
    ("absolutely fantastic experience", "positive"),
    ("what a wonderful day", "positive"),
    ("i am so happy with it", "positive"),
    ("best thing ever", "positive"),
    ("i really like this a lot", "positive"),
    ("delightful and pleasant", "positive"),
    ("i hate this", "negative"),
    ("this is terrible", "negative"),
    ("absolutely awful experience", "negative"),
    ("what a horrible day", "negative"),
    ("i am so disappointed", "negative"),
    ("worst thing ever", "negative"),
    ("i really dislike this a lot", "negative"),
    ("dreadful and unpleasant", "negative"),
]


def _build_model() -> Pipeline:
    texts = [t for t, _ in _TRAIN]
    labels = [label for _, label in _TRAIN]
    model = Pipeline(
        [
            ("tfidf", TfidfVectorizer(ngram_range=(1, 2))),
            ("clf", LogisticRegression(max_iter=1000)),
        ]
    )
    model.fit(texts, labels)
    return model


_MODEL = _build_model()


def predict(text: str) -> dict:
    """Return label, confidence, and per-class scores for a piece of text."""
    proba = _MODEL.predict_proba([text])[0]
    classes = list(_MODEL.classes_)
    idx = int(proba.argmax())
    return {
        "label": classes[idx],
        "confidence": float(proba[idx]),
        "scores": {c: float(p) for c, p in zip(classes, proba)},
    }
