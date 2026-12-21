"""Swift ソースコードからコメント・文字列リテラルを除外して import 宣言を抽出する。"""

from dataclasses import dataclass
from typing import FrozenSet, List, Optional, Tuple

from .model import SwiftImport

_ACCESS_MODIFIERS: FrozenSet[str] = frozenset(
    {"public", "internal", "private", "fileprivate", "package"}
)
_IMPORT_KIND_KEYWORDS: FrozenSet[str] = frozenset(
    {
        "typealias",
        "struct",
        "class",
        "enum",
        "protocol",
        "let",
        "var",
        "func",
        "operator",
    }
)
_DIRECTIVE_KEYWORDS: FrozenSet[str] = frozenset(
    {"if", "elseif", "else", "endif", "warning", "error", "sourceLocation"}
)
_BOUNDARY_KINDS: FrozenSet[str] = frozenset({"NEWLINE", "SEMI"})
_SINGLE_CHAR_TOKENS = {
    ";": "SEMI",
    ".": "DOT",
    ":": "COLON",
    "(": "LPAREN",
    ")": "RPAREN",
}


@dataclass(frozen=True)
class _Token:
    """字句解析で切り出した 1 トークン。"""

    kind: str
    text: str
    line: int


class _SwiftScanner:
    """コメント・文字列（Raw 文字列・補間含む）をスキップしながらトークン化する。"""

    def __init__(self, source: str) -> None:
        self._src = source
        self._len = len(source)
        self._pos = 0
        self._line = 1

    def tokenize(self) -> List[_Token]:
        """責務: ソース全体から構文解析に必要なトークン列を生成する。"""
        tokens: List[_Token] = []
        while self._pos < self._len:
            token = self._next_token()
            if token is not None:
                tokens.append(token)
        return tokens

    def _next_token(self) -> Optional[_Token]:
        """責務: 現在位置から 1 トークン読み取るか、空白・コメント・文字列をスキップする。"""
        ch = self._src[self._pos]
        if ch in " \t\r":
            self._pos += 1
            return None
        if ch == "\n":
            line = self._line
            self._pos += 1
            self._line += 1
            return _Token("NEWLINE", "\n", line)
        if self._try_skip_comment():
            return None
        if self._try_skip_string():
            return None
        return self._read_symbol_or_ident()

    def _read_symbol_or_ident(self) -> Optional[_Token]:
        """責務: 記号・属性・ディレクティブ・識別子のいずれかを読み取る。"""
        ch = self._src[self._pos]
        line = self._line
        if ch == "#":
            return self._read_hash_construct(line)
        if ch == "`":
            return self._read_backtick_ident(line)
        if ch == "@":
            return self._read_at_attribute(line)
        if ch.isalpha() or ch == "_":
            return self._read_ident(line)
        if ch in _SINGLE_CHAR_TOKENS:
            self._pos += 1
            return _Token(_SINGLE_CHAR_TOKENS[ch], ch, line)
        self._pos += 1
        return _Token("OTHER", ch, line)

    def _try_skip_comment(self) -> bool:
        """責務: 現在位置がコメント開始ならスキップし True を返す。"""
        if self._src.startswith("//", self._pos):
            self._pos += 2
            while self._pos < self._len and self._src[self._pos] != "\n":
                self._pos += 1
            return True
        if self._src.startswith("/*", self._pos):
            self._skip_block_comment()
            return True
        return False

    def _skip_block_comment(self) -> None:
        """責務: ネスト可能な /* ... */ ブロックコメントを深さカウンタで読み飛ばす。"""
        self._pos += 2
        depth = 1
        while self._pos < self._len and depth > 0:
            if self._src.startswith("/*", self._pos):
                depth += 1
                self._pos += 2
            elif self._src.startswith("*/", self._pos):
                depth -= 1
                self._pos += 2
            else:
                if self._src[self._pos] == "\n":
                    self._line += 1
                self._pos += 1

    def _try_skip_string(self) -> bool:
        """責務: 通常文字列・複数行文字列・Raw 文字列の開始ならスキップし True を返す。"""
        hashes = self._count_hashes(self._pos)
        quote_pos = self._pos + hashes
        if quote_pos >= self._len or self._src[quote_pos] != '"':
            return False
        is_multiline = self._src.startswith('"""', quote_pos)
        self._pos = quote_pos + (3 if is_multiline else 1)
        self._consume_string_body(hashes, is_multiline)
        return True

    def _count_hashes(self, start: int) -> int:
        """責務: start 位置から連続する '#' の個数を数える。"""
        idx = start
        while idx < self._len and self._src[idx] == "#":
            idx += 1
        return idx - start

    def _is_string_end(self, hashes: int, is_multiline: bool) -> bool:
        """責務: 現在位置が文字列の終了デリミタに一致するか判定し、一致時は位置を進める。"""
        quotes = '"""' if is_multiline else '"'
        delimiter = quotes + ("#" * hashes)
        if self._src.startswith(delimiter, self._pos):
            self._pos += len(delimiter)
            return True
        return False

    def _consume_string_body(self, hashes: int, is_multiline: bool) -> None:
        """責務: 文字列本体を終了デリミタまで消費する（補間式・エスケープ含む）。"""
        while self._pos < self._len:
            if self._is_string_end(hashes, is_multiline):
                return
            ch = self._src[self._pos]
            if ch == "\n":
                self._line += 1
                self._pos += 1
                if not is_multiline:
                    return
                continue
            if ch == "\\":
                self._handle_string_escape(hashes)
                continue
            self._pos += 1

    def _handle_string_escape(self, hashes: int) -> None:
        """責務: 文字列内のエスケープまたは \\#(...) 補間を '#' 個数一致で処理する。"""
        self._pos += 1
        if self._count_hashes(self._pos) < hashes:
            return
        self._pos += hashes
        if self._pos < self._len and self._src[self._pos] == "(":
            self._pos += 1
            self._skip_interpolation()
        elif self._pos < self._len:
            if self._src[self._pos] == "\n":
                self._line += 1
            self._pos += 1

    def _skip_interpolation(self) -> None:
        """責務: 文字列補間式 (...) 内部を対応する ')' までスキップする。"""
        depth = 1
        while self._pos < self._len and depth > 0:
            if self._try_skip_comment() or self._try_skip_string():
                continue
            ch = self._src[self._pos]
            if ch == "`":
                self._read_backtick_ident(self._line)
                continue
            if ch == "\n":
                self._line += 1
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
            self._pos += 1

    def _read_hash_construct(self, line: int) -> Optional[_Token]:
        """責務: #if 等のプリプロセッサ行を読み飛ばすか、その他の # 記号を返す。"""
        self._pos += 1
        ident_start = self._pos
        while self._pos < self._len and (self._src[self._pos].isalnum() or self._src[self._pos] == "_"):
            self._pos += 1
        keyword = self._src[ident_start:self._pos]
        if keyword in _DIRECTIVE_KEYWORDS:
            start_line = self._line
            while (
                self._pos < self._len
                and self._line == start_line
                and self._src[self._pos] != "\n"
            ):
                if self._try_skip_comment() or self._try_skip_string():
                    continue
                self._pos += 1
            return None
        return _Token("OTHER", "#" + keyword, line)

    def _read_backtick_ident(self, line: int) -> _Token:
        """責務: バッククォートで囲まれた識別子を読み取り BACKTICK_IDENT を返す。"""
        self._pos += 1
        start = self._pos
        while self._pos < self._len and self._src[self._pos] not in "`\n":
            self._pos += 1
        text = self._src[start:self._pos]
        if self._pos < self._len and self._src[self._pos] == "`":
            self._pos += 1
        return _Token("BACKTICK_IDENT", text, line)

    def _read_at_attribute(self, line: int) -> _Token:
        """責務: @属性名（@_spi(...) 等の引数付き含む）を読み取り AT_IDENT を返す。"""
        start = self._pos
        self._pos += 1
        while self._pos < self._len and (self._src[self._pos].isalnum() or self._src[self._pos] == "_"):
            self._pos += 1
        text = self._src[start:self._pos]
        if self._pos < self._len and self._src[self._pos] == "(":
            self._pos += 1
            self._skip_interpolation()
        return _Token("AT_IDENT", text, line)

    def _read_ident(self, line: int) -> _Token:
        """責務: 通常の識別子またはキーワードを読み取る。"""
        start = self._pos
        self._pos += 1
        while self._pos < self._len and (self._src[self._pos].isalnum() or self._src[self._pos] == "_"):
            self._pos += 1
        return _Token("IDENT", self._src[start:self._pos], line)


def _skip_to_statement_end(tokens: List[_Token], idx: int) -> int:
    """責務: 現在の文の終端（NEWLINE または SEMI の次）までインデックスを進める。"""
    total = len(tokens)
    while idx < total and tokens[idx].kind not in _BOUNDARY_KINDS:
        idx += 1
    return idx + 1 if idx < total else idx


def _consume_import_modifiers(tokens: List[_Token], idx: int) -> int:
    """責務: import 宣言に先行し得る属性・アクセス修飾子と途中の改行を消費する。"""
    total = len(tokens)
    while idx < total:
        tok = tokens[idx]
        if tok.kind in {"NEWLINE", "AT_IDENT"}:
            idx += 1
            continue
        if tok.kind == "IDENT" and tok.text in _ACCESS_MODIFIERS:
            idx += 1
            continue
        break
    return idx


def _parse_import_statement(
    tokens: List[_Token], idx: int
) -> Tuple[Optional[SwiftImport], int]:
    """責務: 'import' トークン位置から宣言を解析し、抽出した SwiftImport と次位置を返す。"""
    import_line = tokens[idx].line
    pos = idx + 1
    total = len(tokens)
    if pos >= total:
        return None, pos
    next_tok = tokens[pos]
    if (
        next_tok.kind == "IDENT"
        and next_tok.text in _IMPORT_KIND_KEYWORDS
        and pos + 1 < total
        and tokens[pos + 1].kind in {"IDENT", "BACKTICK_IDENT"}
    ):
        pos += 1
    target_tok = tokens[pos]
    if target_tok.kind not in {"IDENT", "BACKTICK_IDENT"}:
        return None, _skip_to_statement_end(tokens, idx)
    found = SwiftImport(module=target_tok.text, line=import_line)
    return found, _skip_to_statement_end(tokens, pos + 1)


def extract_swift_imports(source: str) -> List[SwiftImport]:
    """責務: Swift ソースコードから全 import 宣言（ルートモジュール名と行番号）を抽出する。"""
    tokens = _SwiftScanner(source).tokenize()
    imports: List[SwiftImport] = []
    idx = 0
    total = len(tokens)
    while idx < total:
        if tokens[idx].kind in _BOUNDARY_KINDS:
            idx += 1
            continue
        head = _consume_import_modifiers(tokens, idx)
        if head >= total:
            break
        if tokens[head].kind == "IDENT" and tokens[head].text == "import":
            found, idx = _parse_import_statement(tokens, head)
            if found is not None:
                imports.append(found)
        else:
            idx = _skip_to_statement_end(tokens, head)
    return imports
