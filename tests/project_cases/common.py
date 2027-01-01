"""JSON integer validation without Python's bool/int equality ambiguity."""


def integer(value):
    return type(value) is int
