# Erzeugt App/cities.json: größere Städte mit Namen in den sieben App-Sprachen und Höhe über dem Meeresspiegel.
#
# Quellen (frei, ohne Konto oder Schlüssel; nur dieses Skript greift auf das Netz zu, nicht die App):
#   Wikidata Query Service (CC0): Städte, Einwohner, Koordinaten, Namen, Land
#   Open-Meteo Elevation API (Copernicus DEM GLO-90): Geländehöhe an den Koordinaten
# Aufruf: python3 Tools/make_cities.py App/cities.json     (nur Python-Standardbibliothek, etwa 4 Minuten:
#   Open-Meteo erlaubt im freien Zugang 600 Punkte pro Minute)
#
# Auswahl: ab 300.000 Einwohnern weltweit, ab 100.000 in den Ländern in DENSE, dazu alle Hauptstädte.
# Die Höhe ist die des Geländes am Koordinatenpunkt der Stadt (meist Zentrum), nicht der Mittelwert der Stadt.
import csv, io, json, re, sys, time, urllib.error, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor

LANGS = ['en', 'de', 'es', 'fr', 'it', 'ja', 'nl']
DENSE = 'DE AT CH LI LU BE NL FR IT ES GB IE US CA AU NZ JP'.split()
AGENT = 'city-list-script/1.0'

def fetch(url, data=None, accept='application/json'):
    for attempt in range(6):
        try:
            req = urllib.request.Request(url, data=data, headers={'User-Agent': AGENT, 'Accept': accept})
            with urllib.request.urlopen(req, timeout=120) as r:
                return r.read().decode('utf-8')
        except (urllib.error.URLError, TimeoutError) as e:
            if isinstance(e, urllib.error.HTTPError) and e.code not in (429, 500, 502, 503, 504): raise
            if attempt == 5: raise
            time.sleep(15 * (attempt + 1))

def sparql(query):
    data = urllib.parse.urlencode({'query': query}).encode()
    return list(csv.DictReader(io.StringIO(fetch('https://query.wikidata.org/sparql', data, 'text/csv'))))

# Eine Abfrage für alle Länder (rund 5 s); nach Ländern getrennt laufen die Abfragen in die Zeitgrenze des Dienstes
FIELDS = 'SELECT ?c (MAX(?p) AS ?pop) (SAMPLE(?co) AS ?coord) (SAMPLE(?e) AS ?elev) (SAMPLE(?iso) AS ?cc) WHERE {'
REST = '?c wdt:P625 ?co . FILTER NOT EXISTS { ?c wdt:P576 ?x } OPTIONAL { ?c wdt:P2044 ?e } } GROUP BY ?c'
rows = sparql(f'{FIELDS} ?c wdt:P1082 ?p . FILTER(?p >= 100000) ?c wdt:P31/wdt:P279* wd:Q515 . '
              f'?c wdt:P17/wdt:P297 ?iso . {REST}')
rows = [r for r in rows if float(r['pop']) >= 300_000 or r['cc'] in DENSE]
rows += sparql(f'{FIELDS} ?land wdt:P31 wd:Q3624078 ; wdt:P297 ?iso ; wdt:P36 ?c . ?c wdt:P1082 ?p . {REST}')

cities = {}
for r in rows:
    m = re.fullmatch(r'Point\((\S+) (\S+)\)', r['coord'])
    if not m: continue
    q = r['c'].rsplit('/', 1)[1]
    cities.setdefault(q, {'q': q, 'pop': float(r['pop']), 'cc': r['cc'], 'lon': float(m[1]), 'lat': float(m[2]),
                          'wd': float(r['elev']) if r['elev'] else None, 'names': {}})
ids = list(cities)
print(len(ids), 'Städte aus Wikidata', flush=True)

# Namen; „mul“ ist Wikidatas gemeinsame Bezeichnung für alle Sprachen ohne eigenen Eintrag
langs = ', '.join(f'"{l}"' for l in LANGS + ['mul'])
def labels(ids):
    def load(part):
        values = ' '.join('wd:' + q for q in part)
        return sparql(f'SELECT ?c ?l (LANG(?l) AS ?lang) WHERE {{ VALUES ?c {{ {values} }} ?c rdfs:label ?l . '
                      f'FILTER(LANG(?l) IN ({langs})) }}')
    found = {q: {} for q in ids}
    with ThreadPoolExecutor(3) as pool:
        for result in pool.map(load, [ids[i:i + 250] for i in range(0, len(ids), 250)]):
            for r in result:
                found[r['c'].rsplit('/', 1)[1]][r['lang']] = r['l']
    return found

def clean(name):
    # Klammerzusätze unterscheiden Einträge in Wikidata, sie gehören nicht zum Namen
    name = re.sub(r'\s*[(（].*?[)）]$', '', name)
    return re.sub(r'^(Prefettura di |Ville-préfecture d[eu] |préfecture d[eu] )', '', name)

def complete(raw):
    base = raw.get('en') or raw.get('mul')
    return {l: clean(raw.get(l) or raw.get('mul') or base) for l in LANGS} if base else None

# Provinzen, Kreise und Ballungsräume, die Wikidata auch als Stadt führt
AREA = re.compile(r'(metropolitan area|metropolitan municipality|urban area|province|county|county borough|prefecture)$|^canton of', re.I)
SKIP = {'Q1630'}      # Altona: seit 1938 Teil von Hamburg
for q, raw in labels(ids).items():
    names = complete(raw)
    if not names or AREA.search(names['en']) or q in SKIP:
        print('ausgelassen:', q, raw.get('en') or raw)
        del cities[q]
    else:
        cities[q]['names'] = names
print('Namen geladen', flush=True)

# Gleicher Name im selben Land: nahe beieinander ist es derselbe Ort (z. B. Stadt und Land Bremen), der erste
# Eintrag bleibt. Sonst kommt die Region dazu: „Columbus (Ohio)“, „Columbus (Georgia)“.
groups = {}
for q, c in cities.items():
    groups.setdefault((c['names']['en'], c['cc']), []).append(q)
double = []
for group in groups.values():
    kept = []
    for q in group:
        c = cities[q]
        if any(abs(c['lat'] - cities[k]['lat']) < 0.5 and abs(c['lon'] - cities[k]['lon']) < 0.7 for k in kept):
            print('doppelt:', q, c['names']['en'])
            del cities[q]
        else:
            kept.append(q)
    if len(kept) > 1: double += kept
values = ' '.join('wd:' + q for q in double)
region = {r['c'].rsplit('/', 1)[1]: r['r'].rsplit('/', 1)[1] for r in sparql(
    f'SELECT ?c (SAMPLE(?x) AS ?r) WHERE {{ VALUES ?c {{ {values} }} ?c wdt:P131+ ?x . '
    f'?x wdt:P31/wdt:P279* wd:Q10864048 }} GROUP BY ?c')}
regions = labels(sorted(set(region.values())))
for q in double:
    extra = complete(regions[region[q]]) if q in region else None
    if extra:
        cities[q]['names'] = {l: f'{n} ({extra[l]})' for l, n in cities[q]['names'].items()}
    print('mehrdeutig:', cities[q]['names']['en'])
ids = list(cities)
print(len(ids), 'Städte ausgewählt', flush=True)

# Geländehöhe, höchstens 100 Punkte pro Anfrage
for i in range(0, len(ids), 100):
    part = [cities[q] for q in ids[i:i + 100]]
    url = ('https://api.open-meteo.com/v1/elevation?latitude=' + ','.join(f"{c['lat']:.5f}" for c in part)
           + '&longitude=' + ','.join(f"{c['lon']:.5f}" for c in part))
    for c, e in zip(part, json.loads(fetch(url))['elevation']):
        c['dem'] = e
    time.sleep(0.5)

out = []
for c in sorted(cities.values(), key=lambda c: (-c['pop'], c['q'])):
    names = c['names']
    if c['dem'] is None or c['dem'] != c['dem']:
        print('ohne Höhe:', c['q'], names['en']); continue
    entry = {'id': c['q'], 'country': c['cc'], 'altitude': round(c['dem']), 'name': names['en']}
    local = {l: n for l, n in names.items() if n != names['en']}
    if local: entry['names'] = local
    out.append(entry)
    if c['wd'] is not None and abs(c['wd'] - c['dem']) > 150:
        print(f"Abweichung zu Wikidata: {names['en']} ({c['cc']}): Gelände {c['dem']:.0f} m, Wikidata {c['wd']:.0f} m")
with open(sys.argv[1], 'w', encoding='utf-8') as f:
    f.write('[\n' + ',\n'.join(json.dumps(e, ensure_ascii=False, separators=(',', ':')) for e in out) + '\n]\n')
print(len(out), 'Städte geschrieben')
