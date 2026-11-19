"""Builds assets/opl_meets.tsv, LiftWatch's offline list of past meets.

Input is OpenPowerlifting's bulk CSV export (public domain):
  https://openpowerlifting.gitlab.io/opl-csv/bulk-csv.html

Usage:
  python -I tool/build_meet_index.py path/to/openpowerlifting-latest.zip [since]

One line per meet: date, federation, location, name, lifters, flags.
Flag "a" = attempts are recorded for most lifters, so the meet can be
replayed attempt by attempt. No lifter data is written, only meets.
"""

import csv
import io
import os
import re
import sys
import zipfile


def main():
    zpath = sys.argv[1]
    since = sys.argv[2] if len(sys.argv) > 2 else '2016-01-01'
    out = os.path.join(os.path.dirname(__file__), '..', 'assets', 'opl_meets.tsv')

    z = zipfile.ZipFile(zpath)
    name = next(n for n in z.namelist() if n.endswith('.csv'))
    snapshot = re.search(r'(\d{4}-\d{2}-\d{2})', name).group(1)

    meets = {}
    with z.open(name) as f:
        for row in csv.DictReader(io.TextIOWrapper(f, encoding='utf-8')):
            date = row['Date']
            if date < since:
                continue
            loc = row['MeetCountry'] + ('-' + row['MeetState'] if row['MeetState'] else '')
            key = (date, row['Federation'], loc, row['MeetName'])
            m = meets.setdefault(key, [0, 0])
            m[0] += 1
            if row['Squat1Kg'] or row['Bench1Kg'] or row['Deadlift1Kg']:
                m[1] += 1

    def clean(s):
        return re.sub(r'\s+', ' ', s).strip()

    rows = sorted(meets.items(), key=lambda kv: (kv[0][0], kv[0][1], kv[0][3]), reverse=True)
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        f.write('# LiftWatch meet index. Data: OpenPowerlifting (openpowerlifting.org), public domain.\n')
        f.write(f'# snapshot {snapshot} since {since} meets {len(rows)}\n')
        for (date, fed, loc, mname), (n, att) in rows:
            flags = 'a' if att * 2 >= n else ''
            f.write('\t'.join([date, clean(fed), clean(loc), clean(mname), str(n), flags]) + '\n')
    print(f'{len(rows)} meets since {since} (snapshot {snapshot}) -> {os.path.normpath(out)} '
          f'({os.path.getsize(out) / 1e6:.2f} MB)')


if __name__ == '__main__':
    main()
