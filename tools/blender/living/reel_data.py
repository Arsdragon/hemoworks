"""Shared timing and cuts for the Living Atlas reel."""
SHOTS = [
    # Key, title, international label, accent, facing, swing, pitch, roll.
    ("heart", "Сердце", "HEART", "ff668d", -.08, .68, -.25, -.18),
    ("lung", "Лёгкое", "LUNG", "5be7ff", .15, -.88, -.34, .18),
    ("valve", "Клапан", "VALVE", "ffbf67", .18, .64, -.20, -.17),
    ("driller", "Бурильщик", "DRILLER", "fa77da", .14, .80, -.44, -.28),
    ("phage", "Фаг", "PHAGE", "c490ff", -.27, -.91, -.39, .21),
    ("mite_split", "Делящийся клещ", "SPLITTER", "a6ef74", -.10, -.91, -.30, .27),
]
KEYS = [s[0] for s in SHOTS]
LENGTH = 72
END = LENGTH * len(SHOTS)
FPS = 24
SCENE = "Living-Atlas.blend"
VIDEO = "Living-Atlas.mp4"
AUDIO = "Living-Atlas.wav"
