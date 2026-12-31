"""Domain errors. main.py maps them to HTTP status codes."""


class GenerationError(Exception):
    """The LLM could not be reached (503)."""


class NotFoundError(Exception):
    """Unknown item id (404)."""


class AlreadyGradedError(Exception):
    """This item was already graded (409)."""
