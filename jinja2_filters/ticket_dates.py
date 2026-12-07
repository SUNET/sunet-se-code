# Filters to show the timestamps of JIRA tickets, always in UTC.
from datetime import datetime, timezone

FORMATS = (
    '%Y-%m-%dT%H:%M:%S.%f%z',
    '%Y-%m-%dT%H:%M:%S%z',
    '%Y-%m-%dT%H:%M%z',
    '%Y-%m-%dT%H:%M:%S.%f',
    '%Y-%m-%dT%H:%M:%S',
    '%Y-%m-%dT%H:%M',
    '%Y-%m-%d %H:%M',
    '%Y-%m-%d',
)


def _parse(value):
    text = str(value).strip()
    for fmt in FORMATS:
        try:
            parsed = datetime.strptime(text, fmt)
        except ValueError:
            continue
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=timezone.utc)
        return parsed.astimezone(timezone.utc)
    return None


def ticket_date(value):
    parsed = _parse(value)
    return value if parsed is None else parsed.strftime('%Y-%m-%d')


def ticket_datetime(value):
    parsed = _parse(value)
    return value if parsed is None else parsed.strftime('%Y-%m-%d %H:%M UTC')


def ticket_datetime_pair(value):
    start, _, end = str(value).partition('/')
    end = ticket_datetime(end) if len(end.strip()) > 4 else ''
    return f"{ticket_datetime(start)} - {end}"
