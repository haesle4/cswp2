"""Domain errors. main.py maps them to HTTP status codes."""


class EmptyWordListError(Exception):
    """No study words are stored, so nothing can be generated."""


class GenerationError(Exception):
    """The sentence generator (or the LLM behind it) failed."""
