#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build and check the documentation website. See Documentation/Site/README.md.

The same file is used by Swift-JSON-Macros, Swift-JSON-Vapor and Swift-JSON-Hummingbird.
Standard library only.
"""
import argparse
import datetime
import functools
import html
import http.client
import http.server
import json
import os
import pathlib
import platform
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.parse
from html.parser import HTMLParser

ROOT = pathlib.Path(__file__).resolve().parents[1]
DESIGN = ROOT / 'Documentation/Site'
WORK = ROOT / '.build/site-work'
CONFIG = json.loads((DESIGN / 'site.json').read_text())
FAMILY = json.loads((DESIGN / 'family.json').read_text())
OWNER = 'https://github.com/ThorFuchs'
REPOSITORY = f'{OWNER}/{CONFIG["repository"]}'
BASE = '/' + CONFIG['repository']
HOST = 'https://thorfuchs.github.io'
SEMVER = re.compile(r'(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?$')


class SiteError(Exception):
    """The site must not be published as it is."""


def esc(text):
    return html.escape(str(text), quote=True)


def run(command, cwd=ROOT, **options):
    print('+', ' '.join(map(str, command)), flush=True)
    return subprocess.run([str(c) for c in command], cwd=cwd, check=True, **options)


def git(*arguments):
    return subprocess.check_output(['git', *arguments], cwd=ROOT, text=True).strip()


# Release lines

def newest_tag(major):
    """The newest stable tag of a major version, or its newest prerelease if there is no stable one."""
    found = []
    for tag in git('tag', '--list', f'{major}.*').splitlines():
        match = SEMVER.match(tag)
        if match:
            pre = [(0, int(p), '') if p.isdigit() else (1, 0, p) for p in (match[4] or '').split('.') if p]
            found.append((not pre, tuple(int(match[i]) for i in (1, 2, 3)), pre, tag))
    if not found:
        raise SiteError(f'No release tag for {major}.x. Run: git fetch --tags')
    return max(found)[3]


def code_only(text):
    """A Swift file without its comment lines, which may improve between releases."""
    return [line for line in text.splitlines() if line.strip() and not line.lstrip().startswith('//')]


def same_code(tag):
    """Whether the checkout has the code of a release, and whether its files are identical too."""
    changed = git('diff', '--name-only', tag, '--', 'Package.swift', ':(glob)Sources/**/*.swift').splitlines()
    for name in changed:
        shown = subprocess.run(['git', 'show', f'{tag}:{name}'], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        path = ROOT / name
        if shown.returncode or not path.is_file() or code_only(shown.stdout) != code_only(path.read_text()):
            return False, False
    return True, not changed


class Line:
    """One documented release line: this checkout, or the source of a tag from another branch."""

    def __init__(self, config):
        self.id, self.title = config['id'], config.get('title', '')
        self.example, self.catalogs = config.get('example'), config['catalogs']
        self.version = newest_tag(config['major'])
        self.released = identical = True
        self.source = ROOT
        if config.get('branch'):
            # The folder name is the package identity that the example package refers to.
            self.source = WORK / self.id / CONFIG['repository']
            if not self.source.is_dir():
                git('worktree', 'prune')
                git('worktree', 'add', '--force', '--detach', str(self.source), self.version)
            else:
                subprocess.run(['git', 'checkout', '--quiet', '--detach', self.version], cwd=self.source, check=True)
        else:
            self.released, identical = same_code(self.version)
        self.ref = self.version if self.released else git('rev-parse', 'HEAD')
        self.commit = git('rev-parse', self.ref + '^{commit}')
        # Links to source lines need the exact file, also when only its comments differ.
        self.links = self.version if identical else git('rev-parse', 'HEAD')
        self.date = datetime.date.fromisoformat(git('for-each-ref', '--format=%(creatordate:short)', 'refs/tags/' + self.version))

    @property
    def text(self):
        return f'version {self.version}' if self.released else f'unreleased source after {self.version}'

    @property
    def label(self):
        suffix = f' ({self.title})' if self.title else ''
        return (f'Documentation for {self.version}' if self.released else f'Preview of {self.text}') + suffix

    @property
    def package_line(self):
        requirement = f'from: "{self.version}"' if self.released else f'revision: "{self.commit}"'
        return f'.package(url: "{REPOSITORY}.git", {requirement})'


# DocC

def docc_tool():
    return ['docc'] if shutil.which('docc') else ['xcrun', 'docc']


def own_symbols(graph, folder):
    """Drop re-exported symbols: the Swift JSON site documents them, and their source is not in this repository."""
    prefix = folder.resolve().as_uri() + '/'

    def location(symbol):
        return urllib.parse.quote(urllib.parse.unquote(symbol.get('location', {}).get('uri', '')), safe=':/')

    known = {s['identifier']['precise'] for s in graph['symbols'] if location(s).startswith(prefix)}
    # Members that a type gets from a protocol, such as `!=`, name the type behind this marker.
    known |= {s['identifier']['precise'] for s in graph['symbols']
              if s['identifier']['precise'].partition('::SYNTHESIZED::')[2] in known}
    graph['symbols'] = [s for s in graph['symbols'] if s['identifier']['precise'] in known]
    if not known:
        raise SiteError(f'No public symbols in {folder}')
    graph['relationships'] = [r for r in graph['relationships'] if r['source'] in known]


def build_catalogs(line, site):
    """Compile the DocC catalogs of a line, warnings as errors, and place them below the site root."""
    printed = run(['swift', 'package', 'dump-symbol-graph', '--minimum-access-level', 'public'],
                  cwd=line.source, stdout=subprocess.PIPE, text=True).stdout
    written = re.search(r'^Files written to (.+)$', printed, re.M)
    if not written:
        raise SiteError('swift package dump-symbol-graph wrote no files')
    for catalog in line.catalogs:
        module, path = catalog['module'], catalog['path']
        graphs = WORK / 'graphs' / line.id / module
        shutil.rmtree(graphs, ignore_errors=True)
        graphs.mkdir(parents=True)
        for name in [f'{module}.symbols.json', *(f'{module}@{other}.symbols.json' for other in catalog.get('extends', []))]:
            graph = json.loads((pathlib.Path(written[1]) / name).read_text())
            own_symbols(graph, line.source / 'Sources' / module)
            (graphs / name).write_text(json.dumps(graph))
        output = WORK / 'docc' / line.id / module
        shutil.rmtree(output, ignore_errors=True)
        output.parent.mkdir(parents=True, exist_ok=True)
        run([*docc_tool(), 'convert', line.source / f'Sources/{module}/Documentation.docc',
             '--additional-symbol-graph-dir', graphs, '--fallback-display-name', module,
             '--fallback-bundle-identifier', f'com.github.thorfuchs.{CONFIG["repository"].lower()}.{module.lower()}',
             '--warnings-as-errors', '--source-service', 'github',
             '--source-service-base-url', f'{REPOSITORY}/blob/{line.links}', '--checkout-path', line.source,
             '--transform-for-static-hosting', '--hosting-base-path', f'{BASE}/{path}'.rstrip('/'),
             '--output-path', output])
        dress(output, line)
        shutil.copytree(output, site / path, dirs_exist_ok=True)


def dress(root, line):
    """Put the site's bar above every DocC page and use the site's colors."""
    shutil.copy(DESIGN / 'theme-settings.json', root / 'theme-settings.json')
    links = ''.join(f'<a href="{href}" style="color:#fff">{text}</a>' for text, href in
                    (('All guides', f'{BASE}/#reference'), ('Swift JSON', f'{HOST}/Swift-JSON/'), ('GitHub', REPOSITORY)))
    font = "14px/1.4 -apple-system,BlinkMacSystemFont,'Segoe UI',system-ui,sans-serif"
    bar = (f'<template id="custom-header"><div role="navigation" aria-label="{esc(CONFIG["name"])} documentation" '
           f'style="display:flex;flex-wrap:wrap;align-items:center;gap:6px 18px;padding:8px 22px;font:{font};background:#7c3376;color:#fff">'
           f'<a href="{BASE}/" style="color:#fff;font-weight:650;text-decoration:none">← {esc(CONFIG["name"])}</a>'
           f'<span>{esc(line.label)}</span>'
           f'<span style="margin-left:auto;display:flex;flex-wrap:wrap;gap:4px 16px">{links}</span></div></template>')
    for page in root.rglob('*.html'):
        text, changed = re.subn(r'<body[^>]*>', lambda match: match[0] + bar, page.read_text(), count=1)
        if not changed:
            raise SiteError(f'DocC page without a body: {page.relative_to(root)}')
        page.write_text(text)


def guides(site, catalog):
    """Address and title of every guide of a catalog, in the order of its navigation."""
    index = json.loads((site / catalog['path'] / 'index/index.json').read_text())
    found, pending = {}, list(index['interfaceLanguages']['swift'])
    while pending:
        node = pending.pop(0)
        if node.get('type') == 'article':
            found.setdefault(node['path'].strip('/') + '/', node['title'])
        pending = node.get('children', []) + pending
    prefix = catalog['path'] + '/' if catalog['path'] else ''
    return [(prefix + path, title) for path, title in found.items()]


# Examples

class Examples:
    """Runs every example and compares what it prints or answers with the recorded text."""

    def __init__(self, record):
        self.record, self.shown = record, set()
        self.outputs, self.requests = {}, {}
        self.folder = ROOT / CONFIG['gallery']

    def expect(self, name, text):
        path = self.folder / 'Expected' / (name + '.txt')
        if self.record:
            path.parent.mkdir(exist_ok=True)
            path.write_text(text)
        elif not path.is_file() or path.read_text() != text:
            raise SiteError(f'Example {name} no longer matches {path.relative_to(ROOT)}. It now gives:\n{text}\n'
                            'Accept an intended change with: Scripts/build_site.py --record')
        self.outputs[name] = text

    def run_programs(self):
        """Command-line programs, and files that must not compile (`Rejected`)."""
        names = CONFIG.get('programs', [])
        if names:
            run(['swift', 'build'], cwd=self.folder)
            binaries = pathlib.Path(subprocess.check_output(['swift', 'build', '--show-bin-path'], cwd=self.folder, text=True).strip())
            for name in names:
                self.expect(name, subprocess.run([binaries / name], check=True, stdout=subprocess.PIPE, text=True, timeout=60).stdout)
            for path in sorted((self.folder / 'Rejected').glob('*.swift')):
                self.expect(path.stem, self.rejection(path, binaries))

    def rejection(self, path, binaries):
        plugin = CONFIG['macro_plugin']
        executable = next((p for p in (binaries / f'{plugin}-tool', binaries / plugin) if p.is_file()), None)
        if not executable:
            raise SiteError('Macro plugin not built: ' + plugin)
        compiler = ['swiftc'] if platform.system() == 'Linux' else ['xcrun', 'swiftc', '-target', f'{platform.machine()}-apple-macos15']
        result = subprocess.run([*compiler, '-typecheck', '-swift-version', '6', '-I', binaries, '-I', binaries / 'Modules',
                                 '-load-plugin-executable', f'{executable}#{plugin}', path.name],
                                cwd=path.parent, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120)
        found = [line for line in result.stdout.splitlines() if re.match(re.escape(path.name) + r':\d+:\d+: error: ', line)]
        if not result.returncode or not found:
            raise SiteError(f'{path.name} must be rejected with an error in the file itself:\n{result.stdout}')
        return '\n'.join(found) + '\n'

    def run_servers(self, lines):
        """The recorded requests, sent to the example server of every release line."""
        if 'server' not in CONFIG:
            return
        path = self.folder / 'requests.json'
        requests = json.loads(path.read_text())
        for number, line in enumerate(lines):
            for product in [CONFIG['server']] + ([CONFIG['quickstart']] if number == 0 else []):
                chosen = [r for r in requests if r.get('server', CONFIG['server']) == product]
                self.ask(line, product, chosen, self.record and number == 0)
        if self.record:
            path.write_text(json.dumps(requests, indent=2, ensure_ascii=False) + '\n')
        self.requests = {r['id']: r for r in requests}

    def ask(self, line, product, requests, record):
        package = line.source / line.example
        run(['swift', 'build', '--product', product], cwd=package)
        binaries = subprocess.check_output(['swift', 'build', '--show-bin-path'], cwd=package, text=True).strip()
        with socket.socket() as probe:
            if probe.connect_ex(('127.0.0.1', 8080)) == 0:
                raise SiteError('Port 8080 is in use; the example servers need it')
        with tempfile.TemporaryFile() as log:
            # Containers set HOSTNAME, and Vapor 5 prefers it to the address in the program.
            clean = {key: value for key, value in os.environ.items() if key not in ('HOSTNAME', 'PORT', 'BIND')}
            server = subprocess.Popen([pathlib.Path(binaries) / product], cwd=package, env=clean, stdout=log, stderr=log)
            try:
                for request in requests:
                    status, kind, body = self.send(server, request)
                    if record:
                        request.update(status=status, type=kind, response=body)
                    # Frameworks name a status differently ("Content", "Entity"), so only its number must match.
                    elif (status[:3], kind, body) != (request.get('status', '')[:3], request.get('type'), request.get('response')):
                        raise SiteError(f'{product} of {line.version} answers {request["id"]} with {status} {kind}\n{body}\n'
                                        f'instead of {request.get("status")} {request.get("type")}\n{request.get("response")}')
            except (SiteError, OSError, http.client.HTTPException) as error:
                state = 'is still running' if server.poll() is None else f'ended with status {server.returncode}'
                log.seek(0)
                output = log.read().decode(errors='replace')[-20000:]
                raise SiteError(f'{error or type(error).__name__}\n{product} of {line.version} {state}. Its output:\n{output}') from None
            finally:
                server.terminate()
                try:
                    server.wait(15)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait()

    def send(self, server, request):
        # A crashed server can spend half a minute on its backtrace before it ends.
        deadline = time.monotonic() + 90
        while True:
            connection = http.client.HTTPConnection('127.0.0.1', 8080, timeout=10)
            try:
                connection.request('POST', request['path'], self.body(request).encode(), {'Content-Type': 'application/json'})
                answer = connection.getresponse()
                return f'{answer.status} {answer.reason}', answer.getheader('Content-Type'), answer.read().decode()
            except ConnectionRefusedError:
                if server.poll() is not None or time.monotonic() > deadline:
                    raise SiteError('The example server did not start') from None
                time.sleep(0.2)
            finally:
                connection.close()

    def body(self, request):
        return request['body'] if 'body' in request else (self.folder / request['file']).read_text()


# Pages

def panel(title, text, kind='', copy=None):
    button = f'<button class="copy" type="button" data-copy="{copy}" aria-label="Copy {esc(title)}">Copy</button>' if copy else ''
    ident = f' id="{copy}"' if copy else ''
    return (f'<div class="panel{" " + kind if kind else ""}"><header>{esc(title)}{button}</header>'
            f'<pre{ident} tabindex="0" role="region" aria-label="{esc(title)}"><code>{esc(text.rstrip())}</code></pre></div>')


def code(ident, text, label):
    return (f'<div class="code"><button class="copy" type="button" data-copy="{ident}" aria-label="Copy the {esc(label)}">Copy</button>'
            f'<pre id="{ident}" tabindex="0" role="region" aria-label="{esc(label)}"><code>{esc(text.rstrip())}</code></pre></div>')


def snippet(path, start):
    """The lines of a source file from the one that contains `start` to its closing brace."""
    lines = path.read_text().splitlines()
    first = next((i for i, line in enumerate(lines) if start in line), None)
    if first is None:
        raise SiteError(f'{path.name} has no line with: {start}')
    depth, taken = 0, []
    for line in lines[first:]:
        taken.append(line)
        depth += line.count('{') - line.count('}')
        if depth <= 0:
            break
    indent = len(taken[0]) - len(taken[0].lstrip())
    return '\n'.join(line[indent:] for line in taken)


class Pages:
    def __init__(self, site, lines, examples):
        self.site, self.lines, self.examples = site, lines, examples
        self.by_id = {line.id: line for line in lines}
        self.released = all(line.released for line in lines)
        self.routes = {p.parent.relative_to(site).as_posix() + '/' for p in site.rglob('index.html')}
        self.numbers = iter(range(1, 1000))

    def route(self, path):
        if path not in self.routes:
            raise SiteError('Missing documentation address: ' + path)
        return f'{BASE}/{path}'

    def header(self):
        links = ''.join(f'<a href="{BASE}/{path}">{esc(title)}</a>' for path, title in CONFIG['nav'])
        lead, brand = CONFIG['name'].rsplit(' ', 1)
        return (f'<header class="top"><div class="wrap top-row"><a class="brand" href="{BASE}/" aria-label="{esc(CONFIG["name"])}, home">'
                f'<span class="brand-mark" aria-hidden="true">{{}}</span><span class="brand-name">{esc(lead)} <span>{esc(brand)}</span></span></a>'
                '<button class="nav-toggle" type="button" aria-expanded="false" aria-controls="site-nav">Menu</button>'
                f'<nav id="site-nav" class="site-nav" aria-label="Site">{links}<a href="{REPOSITORY}">GitHub</a></nav></div></header>')

    def banner(self):
        previews = [line for line in self.lines if not line.released]
        if not previews:
            return ''
        return ('<div class="preview-banner" role="note"><div class="wrap"><strong>Preview.</strong> This site documents '
                + esc(' and '.join(line.text for line in previews)) + f'. See the <a href="{REPOSITORY}/releases">published releases</a>.</div></div>')

    def footer(self):
        built = ' and '.join(f'<a href="{REPOSITORY}/tree/{line.ref}">{esc(line.version if line.released else line.text)}</a>' for line in self.lines)
        return (f'<footer class="foot"><div class="wrap foot-grid"><p>Documentation for {esc(CONFIG["name"])} {built}. Released under the '
                f'<a href="{REPOSITORY}/blob/main/LICENSE">Apache License 2.0</a>. {esc(CONFIG.get("notice", ""))}</p>'
                f'<p><a href="{REPOSITORY}">Source</a> · <a href="{REPOSITORY}/releases">Releases</a> · '
                f'<a href="{REPOSITORY}/blob/main/CHANGELOG.md">Changelog</a> · <a href="{REPOSITORY}/issues">Support</a> · '
                f'<a href="{REPOSITORY}/security/advisories/new">Report a vulnerability</a></p></div></footer>')

    def facts(self):
        many = len(self.lines) > 1
        facts = []
        for line in self.lines:
            facts.append((line.title if many else 'Version', f'<a href="{REPOSITORY}/releases/tag/{line.version}">{esc(line.version)}</a>'
                          + ('' if line.released else ' + changes')))
        if not many:
            facts.append(('Released', f'{self.lines[0].date.day} {self.lines[0].date:%B %Y}'))
        facts.append(('Built on', f'<a href="{HOST}/Swift-JSON/">Swift JSON 2</a>'))
        facts.append(('License', f'<a href="{REPOSITORY}/blob/main/LICENSE">Apache 2.0</a>'))
        return ''.join(f'<div><dt>{esc(name)}</dt><dd>{value}</dd></div>' for name, value in facts)

    def reference(self):
        cards = []
        for line in self.lines:
            for catalog in line.catalogs:
                module, prefix = catalog['module'], catalog['path'] + '/' if catalog['path'] else ''
                listed = ''.join(f'<li><a href="{self.route(path)}">{esc(title)}</a></li>' for path, title in guides(self.site, catalog))
                title = module + (f'<span class="visually-hidden"> for {esc(line.title)}</span>' if line.title else '')
                meta = f'{line.title}, {line.text}' if line.title else f'Import {module}'
                cards.append(f'<li><a class="name" href="{self.route(f"{prefix}documentation/{module.lower()}/")}">{title}</a>'
                             f'<p>{esc(catalog["text"])}</p><p class="meta">{esc(meta)}</p>'
                             f'<h3 class="guides">Guides<span class="visually-hidden"> for {module} {esc(line.title)}</span></h3><ul class="guide-list">{listed}</ul></li>')
        return '<ul class="modules reference">' + ''.join(cards) + '</ul>'

    def family(self):
        cards = []
        for member in FAMILY:
            here = member['repository'] == CONFIG['repository']
            name = (f'<span class="name" aria-current="page">{esc(member["name"])}</span>' if here
                    else f'<a class="name" href="{HOST}/{member["repository"]}/">{esc(member["name"])}</a>')
            meta = 'You are here' if here else f'<a href="{OWNER}/{member["repository"]}">Source<span class="visually-hidden"> of {esc(member["name"])}</span> on GitHub</a>'
            opening = '<li class="here">' if here else '<li>'
            cards.append(f'{opening}{name}<p>{esc(member["text"])}</p><p class="meta">{meta}</p></li>')
        return '<ul class="modules family">' + ''.join(cards) + '</ul>'

    def request(self, name):
        """One request as a curl command, with the status, type and body the server answered."""
        request = self.examples.requests[name]
        self.examples.shown.add(name)
        data = f"@{request['file']}" if 'file' in request else request['body']
        command = f"curl -i -X POST -H 'content-type: application/json' \\\n     --data '{data}' localhost:8080{request['path']}"
        title = esc(request['title'])
        return (f'<div class="panel request"><header>{title}<span class="status s{request["status"][0]}">{esc(request["status"])}</span></header>'
                f'<pre class="command"><code><span class="prompt" aria-hidden="true">$ </span>{esc(command)}</code></pre>'
                f'<pre tabindex="0" role="region" aria-label="Answer: {title}"><code>HTTP/1.1 {esc(request["status"])}\n'
                f'Content-Type: {esc(request["type"])}\n\n{esc(request["response"].rstrip())}</code></pre></div>')

    def observed(self, name, text):
        """Text shown only if an example really printed it or a server really answered it."""
        request = self.examples.requests.get(name)
        seen = f'{request["status"]}\n{request["response"]}' if request else self.examples.outputs.get(name, '')
        if text not in seen:
            raise SiteError(f'{name} does not contain: {text}')
        return f'<code>{esc(text)}</code>'

    def source_file(self, name):
        folder = ROOT / CONFIG['gallery']
        for path in (ROOT / CONFIG.get('files', {}).get(name, 'missing'),
                     folder / 'Sources' / pathlib.Path(name).stem / 'main.swift', folder / 'Rejected' / name):
            if path.is_file():
                return path
        raise SiteError('Unknown source file: ' + name)

    def resolve(self, key):
        kind, _, rest = key.partition(':')
        values = {'base': BASE, 'url': f'{HOST}{BASE}/', 'repository': REPOSITORY, 'header': self.header, 'banner': self.banner,
                  'footer': self.footer, 'facts': self.facts, 'reference': self.reference, 'family': self.family}
        if not rest and kind in values:
            value = values[kind]
            return value() if callable(value) else value
        first, _, second = rest.partition(':')
        if kind == 'version':
            return esc(self.by_id[rest].version)
        if kind == 'version_text':
            return esc(self.by_id[rest].text)
        if kind == 'package':
            return esc(self.by_id[rest].package_line)
        if kind == 'tree':
            return f'{REPOSITORY}/tree/{self.by_id[first].ref}/{second}'
        if kind == 'route':
            return self.route(rest)
        if kind == 'observed':
            return self.observed(first, second)
        if kind == 'request':
            return self.request(rest)
        if kind == 'output':
            self.examples.shown.add(rest)
            return panel('Output', self.examples.outputs[rest], 'output')
        if kind == 'error':
            self.examples.shown.add(rest)
            return panel('Compiler', self.examples.outputs[rest], 'output refused')
        if kind == 'file':
            return panel(rest, self.source_file(rest).read_text().replace('// SPDX-License-Identifier: Apache-2.0\n', ''), copy=f'file-{next(self.numbers)}')
        if kind == 'snippet':
            return panel(first, snippet(self.source_file(first), second), copy=f'file-{next(self.numbers)}')
        if kind == 'code':
            text = self.source_file(rest).read_text().replace('// SPDX-License-Identifier: Apache-2.0\n', '')
            return code(f'code-{next(self.numbers)}', text, rest)
        raise SiteError('Unknown placeholder: ' + key)

    def render(self, text):
        return re.sub(r'\{\{(.+?)\}\}(?!\})', lambda match: self.resolve(match[1]), text)

    def write(self):
        landing = self.render((DESIGN / 'index.html').read_text())
        unused = (set(self.examples.outputs) | set(self.examples.requests)) - self.examples.shown
        if unused:
            raise SiteError('Examples missing from the page: ' + ', '.join(sorted(unused)))
        (self.site / 'index.html').write_text(landing)
        head = landing[:landing.index('<main')]
        head = re.sub(r'<title>.*?</title>', f'<title>Page not found · {esc(CONFIG["name"])}</title>', head, flags=re.S)
        head = re.sub(r'<link rel="canonical"[^>]*>\n?', '', head)
        (self.site / '404.html').write_text(
            head + '<main id="main" class="page"><div class="wrap"><h1>Page not found</h1>'
            f'<p class="lead">This address is not part of the {esc(CONFIG["name"])} documentation. The page may have moved between releases.</p>'
            f'<p class="actions"><a class="button primary" href="{BASE}/">Home</a> <a class="button" href="{BASE}/#reference">Guides and reference</a></p>'
            f'</div></main>{self.footer()}</body></html>\n')
        assets = self.site / 'assets'
        assets.mkdir()
        for name in ('site.css', 'site.js', 'favicon.svg'):
            shutil.copy(DESIGN / name, assets)
        shutil.copytree(ROOT / 'Documentation/Identity', assets / 'identity')
        (self.site / '.nojekyll').touch()
        for catalog in (c for line in self.lines for c in line.catalogs if c['path']):
            # A catalog's own root is an empty page of the DocC client; send readers to the module.
            target = self.route(f'{catalog["path"]}/documentation/{catalog["module"].lower()}/')
            (self.site / catalog['path'] / 'index.html').write_text(
                f'<!doctype html><html lang="en"><meta charset="utf-8"><title>{esc(catalog["module"])}</title>'
                f'<meta http-equiv="refresh" content="0; url={target}"><link rel="canonical" href="{HOST}{target}">'
                f'<p><a href="{target}">{esc(catalog["module"])}</a></p></html>\n')
        routes = sorted(self.routes | {''} - {'./'})
        (self.site / 'sitemap.xml').write_text(
            '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
            + ''.join(f'<url><loc>{esc(HOST + BASE + "/" + urllib.parse.quote(route))}</loc></url>\n' for route in routes if route != './')
            + '</urlset>\n')
        (self.site / 'build-info.json').write_text(json.dumps({
            'repository': REPOSITORY, 'channel': 'release' if self.released else 'preview', 'site_commit': git('rev-parse', 'HEAD'),
            'lines': [{'id': line.id, 'version': line.version, 'released': line.released, 'commit': line.commit} for line in self.lines],
        }, indent=2) + '\n')


# Checks

class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.found, self.ids = [], set()

    def handle_starttag(self, tag, attributes):
        for name, value in attributes:
            if value and name in ('href', 'src', 'srcset'):
                self.found.append(value)
            elif name == 'id':
                self.ids.add(value)


def check(site):
    """Every local link leads to a file, every anchor of the landing page exists, listed addresses remain."""
    count, pages = 0, {}
    for page in site.rglob('*.html'):
        pages[page] = Links()
        pages[page].feed(page.read_text())
    anchors = pages[site / 'index.html'].ids
    for page, links in pages.items():
        for link in links.found:
            url = urllib.parse.urlsplit(link)
            if url.scheme or url.netloc:
                continue
            if not url.path or url.path == BASE + '/':
                if url.fragment and url.fragment not in (anchors if url.path else links.ids):
                    raise SiteError(f'Missing anchor in {page.relative_to(site)}: {link}')
            elif url.path.startswith(BASE + '/'):
                target = site / urllib.parse.unquote(url.path[len(BASE) + 1:])
                if not target.is_file() and not (target / 'index.html').is_file():
                    raise SiteError(f'Broken link in {page.relative_to(site)}: {link}')
            else:
                raise SiteError(f'Link outside the site in {page.relative_to(site)}: {link}')
            count += 1
    lost = [path for path in CONFIG.get('keep', []) if not (site / path / 'index.html').is_file()]
    if lost:
        raise SiteError('Published addresses are missing: ' + ', '.join(lost))
    return len(pages), count


def serve(site):
    class Handler(http.server.SimpleHTTPRequestHandler):
        def translate_path(self, path):
            path = urllib.parse.urlsplit(path).path
            return super().translate_path(path[len(BASE):] if path.startswith(BASE + '/') else '/404.html')

    print(f'http://localhost:8770{BASE}/')
    http.server.ThreadingHTTPServer(('127.0.0.1', 8770), functools.partial(Handler, directory=str(site))).serve_forever()


def main():
    parser = argparse.ArgumentParser(description='Build and check the documentation website.')
    parser.add_argument('--output', type=pathlib.Path, default=ROOT / '.build/site', help='folder to write (default: .build/site)')
    parser.add_argument('--record', action='store_true', help='accept the current outputs of the examples')
    parser.add_argument('--serve', action='store_true', help='serve the finished site on localhost:8770')
    options = parser.parse_args()
    site = options.output.resolve()
    if site.exists() and any(site.iterdir()) and not (site / 'build-info.json').is_file():
        parser.error(f'{site} is not empty and not an earlier site')
    try:
        shutil.rmtree(site, ignore_errors=True)
        site.mkdir(parents=True)
        # A failed build keeps the marker, so the next one may replace the folder.
        (site / 'build-info.json').write_text('{}\n')
        lines = [Line(config) for config in CONFIG['lines']]
        examples = Examples(options.record)
        examples.run_programs()
        examples.run_servers(lines)
        for line in lines:
            build_catalogs(line, site)
        pages = Pages(site, lines, examples)
        pages.write()
        count, links = check(site)
    except (SiteError, subprocess.SubprocessError) as error:
        sys.exit(f'error: {error}')
    for line in lines:
        print(line.label)
    print(f'{count} pages, {links} local links checked, {len(examples.outputs) + len(examples.requests)} examples checked: {site}')
    if os.environ.get('GITHUB_OUTPUT'):
        with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
            output.write(f'released={str(pages.released).lower()}\n')
    if options.serve:
        serve(site)


if __name__ == '__main__':
    main()
