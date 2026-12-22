"""Takes Swift source apart, so that a rule about code is not fooled by a comment or a string."""
import re

OPENING = re.compile(r'//|/\*|#*"""|#*"|[()]')
COMMENT_EDGE = re.compile(r"/\*|\*/")
ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "0": "\0", "\n": ""}


class SwiftSource:
    """`code` is the source with comments and the text of strings blanked, line for line and place for place.
    `strings` holds the line and the text of each string literal, with `%@` where a value goes in.

    Raises ValueError for a comment or a long string without an end. No Swift that compiles has one, so it
    means that this reader lost its way and would miss what follows."""

    def __init__(self, text):
        self.text = text
        self.strings = []
        self._kept = list(text)
        self._read_code(0, in_string=False)
        self.code = "".join(self._kept)

    def _read_code(self, place, in_string):
        """Reads on to the end of the file, or to the parenthesis that ends a value inside a string."""
        depth = 0
        while True:
            opening = OPENING.search(self.text, place)
            if not opening:
                return len(self.text)
            token, place = opening.group(), opening.end()
            if token == "(":
                depth += 1
            elif token == ")":
                depth -= 1
                if in_string and depth < 0:
                    return place
            elif token == "//":
                end = self.text.find("\n", place)
                place = self._blank(opening.start(), end if end >= 0 else len(self.text))
            elif token == "/*":
                place = self._read_comment(opening.start())
            else:
                place = self._read_string(opening.start(), token)

    def _read_comment(self, start):
        depth = 0
        for edge in COMMENT_EDGE.finditer(self.text, start):
            depth += 1 if edge.group() == "/*" else -1
            if depth == 0:
                return self._blank(start, edge.end())
        raise ValueError("line %d opens a comment that never ends" % self.line(start))

    def _read_string(self, start, opening):
        hashes = "#" * opening.count("#")
        closing, is_long = opening.strip("#") + hashes, opening.endswith('"""')
        edge = re.compile(r"%s|\\%s(?:(\()|u\{(\w+)\}|(.))%s" % (closing, hashes, "" if is_long else r"|\n"), re.S)
        pieces, place = [], start + len(opening)
        while True:
            stop = edge.search(self.text, place)
            if not stop and is_long:
                raise ValueError("line %d opens a string that never ends" % self.line(start))
            end = stop.start() if stop else len(self.text)
            pieces.append(self.text[place:end])
            place = self._blank(place, end)
            if not stop or stop.group() in (closing, "\n"):
                self.strings.append((self.line(start), "".join(pieces)))
                return stop.end() if stop else place
            value, scalar, escaped = stop.groups()
            if value:
                pieces.append("%@")
                place = self._read_code(stop.end(), in_string=True)
            else:
                pieces.append(chr(int(scalar, 16)) if scalar else ESCAPES.get(escaped, escaped))
                place = self._blank(stop.start(), stop.end())

    def _blank(self, start, end):
        for place in range(start, end):
            if self.text[place] != "\n":
                self._kept[place] = " "
        return end

    def line(self, place):
        return self.text.count("\n", 0, place) + 1
