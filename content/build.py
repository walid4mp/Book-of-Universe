"""Turns the story texts into content/books.json. Run: python3 content/build.py"""
import json, pathlib, re, uuid
here = pathlib.Path(__file__).parent; books = []
for f in sorted(here.glob('stories-*.txt')):
    for part in re.split(r'(?m)^@ ', f.read_text('utf8'))[1:]:
        head, _, body = part.partition('\n')
        cat, slug, owner, title, desc, tags = head.split('|')
        chapters = []
        for ch in re.split(r'(?m)^# ', body)[1:]:
            t, _, text = ch.partition('\n')
            text = re.sub(r'\*\*(.+?):\*\*', r'\1:', text)          # prompts in the self-development stories
            text = re.sub(r'\*\*(.+?)\*\*', r'— \1 —', text).strip()  # poem titles; the reader shows plain text
            chapters.append({'title': t.strip(), 'content': text})
        assert (here / 'covers' / f'{slug}.jpg').exists(), slug
        books.append({'id': str(uuid.uuid5(uuid.NAMESPACE_URL, 'kawn/' + slug)), 'slug': slug, 'category': int(cat), 'owner': owner,
                      'title': title, 'description': desc, 'tags': tags.split(','), 'chapters': chapters})
assert len({b['id'] for b in books}) == len(books)
(here / 'books.json').write_text(json.dumps(books, ensure_ascii=False, indent=1), 'utf8'); print(len(books), 'books')
