import collections, pathlib, re, sys
root = pathlib.Path(__file__).resolve().parent.parent
prompts = list((root / 'presets' / 'prompts').glob('*.md'))
terms = list((root / 'presets' / 'terms').glob('*.md'))
errors = []
if len(prompts) != 44:
    errors.append(f'prompt count {len(prompts)} != 44')
prompt_ids = set()
for path in prompts:
    text = path.read_text(encoding='utf-8')
    m = re.search(r'^---\n(.*?)\n---\n', text, re.S)
    if not m:
        errors.append(f'{path.name}: missing frontmatter')
        continue
    meta = dict(re.findall(r'^([A-Za-z]+): ?(.*)$', m.group(1), re.M))
    for key in ('id', 'name', 'nameEn', 'labels', 'category'):
        if not meta.get(key):
            errors.append(f'{path.name}: missing {key}')
    if meta.get('id') != path.stem:
        errors.append(f'{path.name}: id mismatch')
    if meta.get('id') in prompt_ids:
        errors.append(f'{path.name}: duplicate id')
    prompt_ids.add(meta.get('id'))
    if meta.get('category') not in {'编程', '文书', '思考', '学习', '执行', '其他'}:
        errors.append(f'{path.name}: invalid category {meta.get("category")}')
    labels = [x for x in meta.get('labels', '').split(',') if x.strip()]
    if len(labels) > 3:
        errors.append(f'{path.name}: more than 3 labels')
cats = collections.Counter()
ids = set()
for path in terms:
    text = path.read_text(encoding='utf-8')
    m = re.search(r'^---\n(.*?)\n---\n', text, re.S)
    if not m:
        errors.append(f'{path.name}: missing frontmatter')
        continue
    meta = dict(re.findall(r'^([A-Za-z]+): ?(.*)$', m.group(1), re.M))
    for key in ('id', 'name', 'summary', 'category', 'labels'):
        if not meta.get(key):
            errors.append(f'{path.name}: missing {key}')
    if meta.get('id') != path.stem:
        errors.append(f'{path.name}: id mismatch')
    if meta.get('id') in ids:
        errors.append(f'{path.name}: duplicate id')
    ids.add(meta.get('id'))
    cats[meta.get('category')] += 1
    labels = [x for x in meta.get('labels', '').split(',') if x.strip()]
    if len(labels) > 3:
        errors.append(f'{path.name}: more than 3 labels')
    if len(meta.get('summary', '')) > 120:
        errors.append(f'{path.name}: summary too long')
expected = {'前端': 14, '后端': 12, '测试': 19, '文书': 3, '其他': 3}
if len(terms) != 51:
    errors.append(f'term count {len(terms)} != 51')
if dict(cats) != expected:
    errors.append(f'category counts {dict(cats)} != {expected}')
if errors:
    print('\n'.join(errors))
    sys.exit(1)
print('presets ok: 44 prompts, 51 terms')
