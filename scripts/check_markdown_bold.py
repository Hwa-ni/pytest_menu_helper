"""저장소 Markdown 문서에서 굵게(**) 표시가 깨지는 줄을 찾는다. 필요할 때 손으로 돌린다.

사용법: python3 scripts/check_markdown_bold.py   (문제 없으면 0, 있으면 줄 목록과 1)

CommonMark(GitHub도 같은 규칙)는 문장부호 바로 뒤의 닫는 **에 한글 같은 글자가 붙으면
닫는 표시로 보지 않는다. 그래서 **"실패"**입니다 는 별표가 그대로 보인다.
따옴표를 굵게 밖으로 빼서 "**실패**"입니다 처럼 쓰면 된다.
한 줄 안에서 **가 짝을 이룬다고 보고 검사한다(이 저장소 문서의 쓰는 방식).
"""
import re
import sys
import subprocess
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def _markdown_files():
    try:
        out = subprocess.run(['git', 'ls-files', '*.md'], cwd=ROOT, capture_output=True, text=True, check=True).stdout
        return [ROOT / name for name in out.splitlines()]
    except (OSError, subprocess.CalledProcessError):
        # git이 없는 사본에서도 검사가 돌게 한다.
        return sorted(p for p in ROOT.rglob('*.md') if '.git' not in p.parts)


def _is_space(ch):
    return ch == '' or ch.isspace()


def _is_punct(ch):
    # CommonMark의 문장부호는 유니코드 P·S 분류 전체다(따옴표, 괄호, ·, ■ 포함).
    return ch != '' and unicodedata.category(ch)[0] in 'PS'


def _left_flanking(before, after):
    return not _is_space(after) and (not _is_punct(after) or _is_space(before) or _is_punct(before))


def _right_flanking(before, after):
    return not _is_space(before) and (not _is_punct(before) or _is_space(after) or _is_punct(after))


def broken_bold(line):
    """깨지는 ** 위치(0부터) 목록.

    코드 스팬은 안쪽만 x로 지운다. 백틱은 문장부호로 판정에 쓰이므로 남겨야 한다.
    """
    text = re.sub(r'(`+)(.+?)\1', lambda m: m.group(1) + 'x' * len(m.group(2)) + m.group(1), line)
    runs = [m for m in re.finditer(r'(?<!\*)\*\*(?!\*)', text)]
    bad = []
    for i, m in enumerate(runs):
        before = text[m.start() - 1] if m.start() > 0 else ''
        after = text[m.end()] if m.end() < len(text) else ''
        ok = _left_flanking(before, after) if i % 2 == 0 else _right_flanking(before, after)
        if not ok:
            bad.append(m.start())
    if len(runs) % 2:
        bad.append(runs[-1].start())
    return bad


def main():
    problems = []
    for path in _markdown_files():
        in_fence = False
        for no, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
            if line.lstrip().startswith(('```', '~~~')):
                in_fence = not in_fence
                continue
            if not in_fence and broken_bold(line):
                problems.append(f'{path.relative_to(ROOT)}:{no}: {line.strip()[:80]}')
    if problems:
        print('굵게 표시가 깨지는 줄(따옴표·괄호를 ** 밖으로 빼세요):')
        print('\n'.join(problems))
        return 1
    print('굵게 표시 문제 없음')
    return 0


if __name__ == '__main__':
    sys.exit(main())
