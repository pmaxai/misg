"""Helpers for writing GitHub Actions workflow annotations."""

MAX_MESSAGE = 60000


def _escape_data(value: str) -> str:
    return value.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def _escape_property(value: str) -> str:
    return (
        value.replace("%", "%25")
        .replace("\r", "%0D")
        .replace("\n", "%0A")
        .replace(":", "%3A")
        .replace(",", "%2C")
    )


def emit(level: str, title: str, message: str, file: str = "", line: int = 0, col: int = 0) -> None:
    """Prints one annotation. level is notice, warning or error."""
    if len(message) > MAX_MESSAGE:
        message = "... (cut) ...\n" + message[-MAX_MESSAGE:]
    props = [f"title={_escape_property(title)}"]
    if file:
        props.append(f"file={_escape_property(file)}")
        if line:
            props.append(f"line={line}")
        if col:
            props.append(f"col={col}")
    print(f"::{level} {','.join(props)}::{_escape_data(message)}", flush=True)
