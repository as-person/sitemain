#!/usr/bin/env python3
"""Site chat of somov.org.

A visitor writes in the chat window on the site (text, photos, files); the message is stored here and a Telegram
bot sends it to the owner. The owner answers with Telegram "Reply" on that message (text, photo or file); the
answer is stored and the visitor's window picks it up. Runs on VpsDl behind nginx:
https://dl.somov.org/api/chat/ -> 127.0.0.1:8097.

A visitor is a random id made by their browser (no sign-up). IP addresses are not stored: rate limits keep only
salted hashes in memory. Files live next to the database and are served only to their conversation; anything
that is not a picture is always served as a download, never shown by the browser. The owner sees the visitor's
country as a flag: it is looked up in a local copy of the free DB-IP country database (no outside service), and
only the country code is kept. A visitor who allows notifications gets a browser push (Web Push, encrypted
for their browser only) when the owner answers, even with the site closed. A visitor who leaves an email gets one
"we got your question" letter from me@somov.org (Gmail SMTP); it never carries what the visitor typed. Every answer
of the owner is also sent to that email (with the photo or file attached). No copies go to the owner's Gmail:
everything comes to Telegram. Letters to visitors carry
an unsubscribe link (and List-Unsubscribe headers); after it, no more letters go to that conversation.
Mail to me@somov.org is read from Gmail (IMAP, read-only) and brought to Telegram as a conversation; the owner's
Telegram reply goes back as an email in the same thread. Mailing lists, auto-replies and no-reply senders are not
brought to Telegram; they stay in Gmail.
"""
import base64, csv, email, gzip, html, imaplib, smtplib, hashlib, io, ipaddress, json, os, re, secrets, socket, sqlite3, sys, threading, time, urllib.error, urllib.request
import http.client
from email.message import EmailMessage
from email.policy import default as email_policy
from email.utils import formataddr, make_msgid, parseaddr
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, urlsplit

TOKEN = os.environ['CHAT_BOT_TOKEN'].strip()
OWNER = int(os.environ.get('OWNER_CHAT_ID', '349187009'))
PORT = int(os.environ.get('PORT', '8097'))
DB_PATH = os.environ.get('DB_PATH', '/var/lib/somov-chat/chat.db')
FILES_DIR = os.path.join(os.path.dirname(DB_PATH), 'files')
GEO_DB = os.path.join(os.path.dirname(DB_PATH), 'geoip.db')
GEO_URL = 'https://download.db-ip.com/free/dbip-country-lite-{}.csv.gz'   # CC BY 4.0, IP Geolocation by DB-IP
ORIGINS = {'https://somov.org', 'http://127.0.0.1:8080', 'http://localhost:8080'}
API = f'https://api.telegram.org/bot{TOKEN}/'
FILE_API = f'https://api.telegram.org/file/bot{TOKEN}/'
VAPID_PRIVATE = os.environ.get('VAPID_PRIVATE', '')   # base64url P-256 private number; signs the pushes
VAPID_PUBLIC = os.environ.get('VAPID_PUBLIC', '')     # base64url uncompressed public point; given to browsers
SMTP_USER = os.environ.get('GMAIL_USER', '')           # the Gmail account that has me@somov.org as "Send mail as"
SMTP_PASSWORD = os.environ.get('GMAIL_APP_PASSWORD', '').replace(' ', '')   # Google shows it in groups of four
MAIL_FROM = os.environ.get('MAIL_FROM', 'me@somov.org')
MAIL_PER_IP, MAIL_PER_DAY = 3, 50   # letters: anyone can type somebody else's address, so they are few
EMAIL_RE = re.compile(r'^[^@\s<>"]+@[^@\s<>"]+\.[A-Za-z]{2,}$')

MAX_TEXT, MAX_CONTACT, MAX_PAGE, MAX_BODY = 2000, 120, 200, 8192
MAX_FILE = 10 * 1024 * 1024                       # one file from a visitor
OWNER_FILE = 20 * 1024 * 1024                     # bots can download at most 20 MB from Telegram
FILES_TOTAL = 2 * 1024 ** 3                       # all stored files together
PER_MINUTE, PER_DAY, ALL_PER_DAY = 6, 40, 400     # messages (and files) from one IP; from everybody
BYTES_PER_DAY = 60 * 1024 * 1024                  # uploaded by one IP in a day
KEEP_DAYS = 365                                   # a conversation silent this long is deleted
VISITOR_RE = re.compile(r'^[0-9a-f]{32}$')

HELP = ('Здесь приходят сообщения из чата на somov.org.\n\n'
        'Чтобы ответить посетителю, смахните его сообщение влево (или нажмите «Ответить») и напишите ответ: '
        'он появится у посетителя в окне чата. Можно ответить фото или файлом (до 20 МБ). '
        'Отвечать можно и на свои прошлые ответы в этой переписке.')


def log(*parts):
    print(*parts, file=sys.stderr, flush=True)


os.makedirs(FILES_DIR, exist_ok=True)
db = sqlite3.connect(DB_PATH, check_same_thread=False)
db.executescript('''
CREATE TABLE IF NOT EXISTS threads (id TEXT PRIMARY KEY, n INTEGER NOT NULL UNIQUE, contact TEXT NOT NULL DEFAULT '',
  lang TEXT NOT NULL DEFAULT '', created INTEGER NOT NULL, active INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS messages (id INTEGER PRIMARY KEY AUTOINCREMENT, thread TEXT NOT NULL, owner INTEGER NOT NULL,
  text TEXT NOT NULL, page TEXT NOT NULL DEFAULT '', t INTEGER NOT NULL, sent INTEGER NOT NULL DEFAULT 0);
CREATE INDEX IF NOT EXISTS messages_thread ON messages (thread, id);
CREATE TABLE IF NOT EXISTS files (id TEXT PRIMARY KEY, thread TEXT NOT NULL, name TEXT NOT NULL, mime TEXT NOT NULL,
  size INTEGER NOT NULL, image INTEGER NOT NULL, t INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS tg (msg INTEGER PRIMARY KEY, thread TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS state (k TEXT PRIMARY KEY, v TEXT NOT NULL);
''')
if 'file' not in [row[1] for row in db.execute('PRAGMA table_info(messages)')]:
    db.execute("ALTER TABLE messages ADD COLUMN file TEXT NOT NULL DEFAULT ''")
if 'src' not in [row[1] for row in db.execute('PRAGMA table_info(messages)')]:   # 'mail': came by email
    db.execute("ALTER TABLE messages ADD COLUMN src TEXT NOT NULL DEFAULT ''")
if 'cc' not in [row[1] for row in db.execute('PRAGMA table_info(messages)')]:
    db.execute("ALTER TABLE messages ADD COLUMN cc TEXT NOT NULL DEFAULT ''")
thread_columns = [row[1] for row in db.execute('PRAGMA table_info(threads)')]
if 'mailed' not in thread_columns:
    db.execute("ALTER TABLE threads ADD COLUMN mailed TEXT NOT NULL DEFAULT ''")
if 'nomail' not in thread_columns:   # the visitor unsubscribed from letters
    db.execute('ALTER TABLE threads ADD COLUMN nomail INTEGER NOT NULL DEFAULT 0')
if 'unsub' not in thread_columns:    # random token of the unsubscribe link (the visitor id must stay secret)
    db.execute("ALTER TABLE threads ADD COLUMN unsub TEXT NOT NULL DEFAULT ''")
if 'mail' not in thread_columns:     # 1: a conversation started by a letter to me@somov.org (no browser has its id)
    db.execute('ALTER TABLE threads ADD COLUMN mail INTEGER NOT NULL DEFAULT 0')
if 'verified' not in thread_columns:  # the address the visitor confirmed from its mailbox; answers go only there
    db.execute("ALTER TABLE threads ADD COLUMN verified TEXT NOT NULL DEFAULT ''")
if 'vtoken' not in thread_columns:    # token of the link in the last confirmation letter (sent to `mailed`)
    db.execute("ALTER TABLE threads ADD COLUMN vtoken TEXT NOT NULL DEFAULT ''")
db.execute('CREATE TABLE IF NOT EXISTS push (endpoint TEXT PRIMARY KEY, thread TEXT NOT NULL, p256dh TEXT NOT NULL, '
           'auth TEXT NOT NULL, t INTEGER NOT NULL)')
db.commit()
lock = threading.Lock()
wake = threading.Event()   # a new visitor message: send it to Telegram now


def q(sql, *args):
    with lock:
        return db.execute(sql, args).fetchall()


def run(sql, *args):
    with lock:
        cur = db.execute(sql, args)
        db.commit()
        return cur


def state(key, value=None):
    if value is None:
        row = q('SELECT v FROM state WHERE k = ?', key)
        return row[0][0] if row else None
    run('INSERT OR REPLACE INTO state (k, v) VALUES (?, ?)', key, str(value))


# -- Country of an IP (local DB-IP copy, refreshed monthly) -------------------

geo_lock = threading.Lock()
geo = None


def geo_open():
    global geo
    with geo_lock:
        geo = sqlite3.connect(f'file:{GEO_DB}?mode=ro', uri=True, check_same_thread=False) if os.path.exists(GEO_DB) else None


def geo_update():
    """Downloads the country database when the copy is older than a month (DB-IP publishes one each month)."""
    if os.path.exists(GEO_DB) and time.time() - os.path.getmtime(GEO_DB) < 32 * 86400:
        return
    now = time.gmtime()
    months = [f'{now.tm_year}-{now.tm_mon:02d}',
              f'{now.tm_year - (now.tm_mon == 1)}-{(now.tm_mon - 2) % 12 + 1:02d}']   # the new one may be late
    for month in months:
        try:
            request = urllib.request.Request(GEO_URL.format(month), headers={'User-Agent': 'somov-chat/1.0'})
            with urllib.request.urlopen(request, timeout=120) as response:
                packed = response.read()
            break
        except (urllib.error.URLError, OSError) as error:
            log('geoip download', month, error)
    else:
        return
    tmp = GEO_DB + '.tmp'
    if os.path.exists(tmp):
        os.remove(tmp)
    build = sqlite3.connect(tmp)
    build.execute('CREATE TABLE v4 (start INTEGER PRIMARY KEY, end INTEGER NOT NULL, cc TEXT NOT NULL)')
    build.execute('CREATE TABLE v6 (start BLOB PRIMARY KEY, end BLOB NOT NULL, cc TEXT NOT NULL) WITHOUT ROWID')
    v4, v6, count = [], [], 0   # written in small batches: the service has little memory
    for first, last, cc in csv.reader(io.TextIOWrapper(gzip.GzipFile(fileobj=io.BytesIO(packed)), 'ascii')):
        a, b = ipaddress.ip_address(first), ipaddress.ip_address(last)
        if a.version == 4:
            v4.append((int(a), int(b), cc))
        else:
            v6.append((a.packed, b.packed, cc))
        count += 1
        if len(v4) + len(v6) >= 20000:
            build.executemany('INSERT OR REPLACE INTO v4 VALUES (?, ?, ?)', v4)
            build.executemany('INSERT OR REPLACE INTO v6 VALUES (?, ?, ?)', v6)
            v4, v6 = [], []
    build.executemany('INSERT OR REPLACE INTO v4 VALUES (?, ?, ?)', v4)
    build.executemany('INSERT OR REPLACE INTO v6 VALUES (?, ?, ?)', v6)
    build.commit()
    build.close()
    os.replace(tmp, GEO_DB)
    geo_open()
    log(f'geoip {month}: {count} ranges')


def country(ip):
    """Two-letter country code of an IP address, or ''."""
    try:
        address = ipaddress.ip_address(ip)
    except ValueError:
        return ''
    if address.version == 6 and address.ipv4_mapped:
        address = address.ipv4_mapped
    with geo_lock:
        if geo is None:
            return ''
        if address.version == 4:
            row = geo.execute('SELECT end, cc FROM v4 WHERE start <= ? ORDER BY start DESC LIMIT 1', (int(address),)).fetchone()
            hit = row and int(address) <= row[0]
        else:
            row = geo.execute('SELECT end, cc FROM v6 WHERE start <= ? ORDER BY start DESC LIMIT 1', (address.packed,)).fetchone()
            hit = row and address.packed <= row[0]
    return row[1] if hit and re.fullmatch(r'[A-Z]{2}', row[1]) and row[1] != 'ZZ' else ''


def flag(cc):
    return ''.join(chr(0x1F1E6 + ord(c) - 65) for c in cc) + f' {cc}' if cc else ''


# -- Files ------------------------------------------------------------------

def sniff(data):
    """The real type of a picture by its first bytes; '' for anything else (the name and the browser can lie)."""
    if data[:8] == b'\x89PNG\r\n\x1a\n':
        return 'image/png'
    if data[:3] == b'\xff\xd8\xff':
        return 'image/jpeg'
    if data[:6] in (b'GIF87a', b'GIF89a'):
        return 'image/gif'
    if data[:4] == b'RIFF' and data[8:12] == b'WEBP':
        return 'image/webp'
    return ''


def file_name(name):
    name = re.sub(r'[\x00-\x1f\x7f"\\/:*?<>|]', '', os.path.basename(str(name or '').replace('\\', '/'))).strip(' .')
    return name[-120:] or 'file'


files_lock = threading.Lock()   # quota check and write as one step, so parallel uploads can't overshoot


def store_file(thread, name, data):
    """Save a file and return its id, or '' when it would not fit under FILES_TOTAL."""
    fid = secrets.token_hex(16)
    mime = sniff(data)
    with files_lock:
        if files_total() + len(data) > FILES_TOTAL:
            return ''
        path = os.path.join(FILES_DIR, fid)
        try:
            with open(path, 'wb') as out:
                out.write(data)
            run('INSERT INTO files (id, thread, name, mime, size, image, t) VALUES (?, ?, ?, ?, ?, ?, ?)',
                fid, thread, file_name(name), mime or 'application/octet-stream', len(data), int(bool(mime)), int(time.time()))
        except BaseException:
            try:
                os.remove(path)
            except OSError:
                pass
            raise
    return fid


def files_total():
    return q('SELECT COALESCE(SUM(size), 0) FROM files')[0][0]


def size_text(size):
    return f'{size / 1024 / 1024:.1f} МБ' if size >= 1024 * 1024 else f'{max(1, round(size / 1024))} КБ'


# -- Telegram ---------------------------------------------------------------

class TelegramError(RuntimeError):
    """Telegram could not be reached or said no. Only this means 'try the same thing again later'."""


def call(method, request, wait):
    name = threading.current_thread().name
    busy[name] = time.time()
    try:
        return call_now(method, request, wait)
    finally:
        busy.pop(name, None)
        if name in LIMITS:
            beat(name)   # a long call that has just ended is work done, not silence


def call_now(method, request, wait):
    try:
        with urllib.request.urlopen(request, timeout=wait) as response:
            return json.load(response)['result']
    except urllib.error.HTTPError as error:
        # The body says why (never the token); the URL with the token is not logged
        try:
            body = error.read()[:200]
        except Exception:   # the answer broke off while being read
            body = b''
        raise TelegramError(f'{method}: {error.code} {body!r}') from None
    except urllib.error.URLError as error:
        raise TelegramError(f'{method}: {no_token(error.reason)}') from None
    except (OSError, http.client.HTTPException, ValueError) as error:
        # A timeout while reading the answer, a dropped connection, a broken reply:
        # not a URLError, and the updates thread died of one on 2026-12-16
        raise TelegramError(f'{method}: {type(error).__name__} {no_token(error)}') from None


def no_token(error):
    """Some errors (InvalidURL, unknown url type) quote the URL, and the URL holds the token."""
    return str(error).replace(TOKEN, '<token>') if TOKEN else str(error)


def tg(method, wait=15, **params):
    """Calls the Bot API; `wait` is the HTTP timeout (Telegram's own `timeout` goes in params)."""
    request = urllib.request.Request(API + method, json.dumps(params).encode(), {'Content-Type': 'application/json'})
    return call(method, request, wait)


def tg_upload(method, field, name, data, mime, **params):
    if 'caption' in params:
        params['caption'] = fit(params['caption'], 1024)
    boundary = secrets.token_hex(16)
    parts = [f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n'.encode()
             + (json.dumps(v) if isinstance(v, (dict, list)) else str(v)).encode() + b'\r\n' for k, v in params.items()]
    parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{field}"; filename="{file_name(name)}"\r\n'
                 f'Content-Type: {mime}\r\n\r\n'.encode() + data + b'\r\n')
    parts.append(f'--{boundary}--\r\n'.encode())
    request = urllib.request.Request(API + method, b''.join(parts),
                                     {'Content-Type': f'multipart/form-data; boundary={boundary}'})
    return call(method, request, 180)


def fit(text, units):
    """Telegram limits text in UTF-16 units (an emoji is two), not in Python characters."""
    text = text.encode('utf-8', 'replace').decode('utf-8')   # lone surrogates from raw 8-bit mail headers
    raw = text.encode('utf-16-le')
    return text if len(raw) <= units * 2 else raw[:units * 2].decode('utf-16-le', 'ignore')


def say(text, reply_to=None):
    params = {'chat_id': OWNER, 'text': fit(text, 4096), 'link_preview_options': {'is_disabled': True}}
    if reply_to:
        params['reply_parameters'] = {'message_id': reply_to, 'allow_sending_without_reply': True}
    return tg('sendMessage', **params)


def deliver():
    """Sends stored visitor messages to the owner, in order; what Telegram cannot take now is retried later.
    A message that can never go as it is (Telegram refuses it, its file is gone, it hung the service twice, or it
    fails again and again) goes as words only, or as a short notice: it must not block the queue for good."""
    rows = q('SELECT m.id, m.thread, m.text, m.page, m.file, m.cc, t.n, t.contact, t.lang, t.verified, '
             '(SELECT COUNT(*) FROM messages WHERE thread = m.thread AND id < m.id) '
             'FROM messages m JOIN threads t ON t.id = m.thread WHERE m.owner = 0 AND m.sent = 0 ORDER BY m.id')
    for mid, thread, text, page, fid, cc, n, contact, lang, verified, before in rows:
        beat('sender')   # a long queue of files is work, not a hang
        lines = [f'💬 #{n}' + (' · новый собеседник' if before == 0 else ''), '']
        if text:
            lines += [text, '']
        if contact:
            confirmed = not EMAIL_RE.match(contact) or verified.lower() == contact.lower()
            lines.append(f'✉️ {contact}' + ('' if confirmed else ' (не подтверждена)'))
        lines.append(' · '.join(x for x in (flag(cc), f'📄 {page or "/"}', lang) if x))
        caption = '\n'.join(lines).strip()
        fail = 'hung' if hung('message', mid) else 'errors' if send_errors.get(mid, 0) >= 3 else None
        sent = None
        if not fail:
            working('sender', 'message', mid)
            try:
                sent, fail = send_visitor_message(fid, caption)
            except RuntimeError as error:   # Telegram unreachable, busy or failing: later, in order
                log('send failed:', error)
                return
            except Exception as error:      # a fault of this one message: counted, then it goes as words
                send_errors[mid] = send_errors.get(mid, 0) + 1
                log('send failed:', type(error).__name__, error)
                return
            finally:
                working('sender')
        if fail:
            log(f'message {mid}: words only ({fail})')
            try:
                sent = say(caption + ('\n\n⚠️ файл не удалось переслать' if fid else ''))
            except RuntimeError as error:
                if ': 400 ' not in str(error):
                    log('send as text failed:', error)
                    return
                try:   # refused even as words: a short notice the owner can still answer
                    sent = say(f'💬 #{n}: сообщение не удалось показать здесь (Telegram отказал). '
                               'Ответить можно как обычно, через «Ответить».')
                except RuntimeError as again:
                    log('notice failed:', again)
                    return
        run('INSERT OR REPLACE INTO tg (msg, thread) VALUES (?, ?)', sent['message_id'], thread)
        run('UPDATE messages SET sent = 1 WHERE id = ?', mid)
        send_errors.pop(mid, None)


send_errors = {}   # message id -> faults of its own (not Telegram being away), since this start


def send_visitor_message(fid, caption):
    """(sent, None), or (None, why) when the message cannot go as it is. RuntimeError: try again later."""
    stored = q('SELECT name, mime, size, image FROM files WHERE id = ?', fid) if fid else []
    if stored:
        name, mime, size, image = stored[0]
        try:
            with open(os.path.join(FILES_DIR, fid), 'rb') as source:
                data = source.read()
        except FileNotFoundError:
            return None, 'missing'
    try:
        if not stored:
            return say(caption), None
        if image and size <= 10 * 1024 * 1024:
            try:
                return tg_upload('sendPhoto', 'photo', name, data, mime, chat_id=OWNER, caption=caption), None
            except RuntimeError as error:   # too large in pixels, odd format: send it as a file
                log('photo as file:', error)
        return tg_upload('sendDocument', 'document', name, data, mime, chat_id=OWNER, caption=caption), None
    except RuntimeError as error:
        if ': 400 ' in str(error):
            return None, 'refused'
        raise


def owner_file(message):
    """(file_id, name, size) of a photo or a file in the owner's message, or None."""
    if message.get('photo'):
        photo = message['photo'][-1]   # the largest size
        return photo['file_id'], 'photo.jpg', photo.get('file_size', 0)
    for kind in ('document', 'video', 'animation', 'audio', 'voice'):
        item = message.get(kind)
        if item:
            return item['file_id'], item.get('file_name') or kind, item.get('file_size', 0)
    return None


def owner_message(message, stored=lambda: None):
    """`stored` is called once the answer is in the database: from then on it must not be brought again."""
    text = (message.get('text') or message.get('caption') or '').strip()
    attached = owner_file(message)
    if message.get('text', '').startswith('/'):
        say(HELP)
        return
    reply = message.get('reply_to_message')
    if not reply:
        say('Чтобы ответить посетителю, нажмите «Ответить» на его сообщении.', message['message_id'])
        return
    row = q('SELECT thread FROM tg WHERE msg = ?', reply['message_id'])
    if not row:
        say('Не нашёл переписку для этого сообщения: ответьте на сообщение посетителя.', message['message_id'])
        return
    if not text and not attached:
        say('Можно отвечать текстом, фото или файлом.', message['message_id'])
        return
    thread = row[0][0]
    fid = ''
    if attached:
        file_id, name, size = attached
        if size > OWNER_FILE or files_total() + size > FILES_TOTAL:
            say('Файл слишком большой: можно до 20 МБ.', message['message_id'])
            return
        try:
            path = tg('getFile', file_id=file_id)['file_path']
            busy[threading.current_thread().name] = time.time()   # a slow download is work, not a hang
            try:
                with urllib.request.urlopen(FILE_API + path, timeout=120) as response:
                    data = response.read(OWNER_FILE + 1)
            finally:
                busy.pop(threading.current_thread().name, None)
                beat(threading.current_thread().name)
        except (RuntimeError, urllib.error.URLError, OSError, http.client.HTTPException) as error:
            log('owner file:', type(error).__name__)
            say('Не удалось забрать файл из Telegram, попробуйте ещё раз.', message['message_id'])
            return
        if len(data) > OWNER_FILE:
            say('Файл слишком большой: можно до 20 МБ.', message['message_id'])
            return
        fid = store_file(thread, name, data)
        if not fid:
            say('Файл слишком большой: можно до 20 МБ.', message['message_id'])
            return
    now = int(time.time())
    run('INSERT INTO messages (thread, owner, text, t, sent, file) VALUES (?, 1, ?, ?, 1, ?)', thread, text[:4000], now, fid)
    stored()
    run('UPDATE threads SET active = ? WHERE id = ?', now, thread)
    run('INSERT OR REPLACE INTO tg (msg, thread) VALUES (?, ?)', message['message_id'], thread)
    threading.Thread(target=push, args=(thread, text, fid), daemon=True).start()
    threading.Thread(target=reply_letter, args=(thread, text, fid), daemon=True).start()
    try:   # a quiet "delivered" mark on the answer
        tg('setMessageReaction', chat_id=OWNER, message_id=message['message_id'],
           reaction=[{'type': 'emoji', 'emoji': '👍'}])
    except RuntimeError:
        try:   # the answer is stored already: a failure here must not bring it again
            say('✓ Ответ отправлен', message['message_id'])
        except RuntimeError as error:
            log('delivered mark:', error)


def updates():
    """The owner's answers from Telegram. Whatever goes wrong, the loop goes on: without it answers are lost
    (it died of a timeout on 2026-12-16 and nobody saw it for two days). The offset moves past an answer only
    once the answer was handled: an error before that brings it again, it is not dropped."""
    offset = None
    while True:
        beat('updates')
        try:
            if offset is None:
                offset = int(state('offset') or 0)
            for update in tg('getUpdates', 60, offset=offset, timeout=50, allowed_updates=['message']):
                beat('updates')
                message = update.get('message') or {}
                if message.get('chat', {}).get('id') == OWNER:   # anybody else who finds the bot gets nothing
                    if hung('update', update['update_id']):
                        log('update skipped: the service hung on it twice')
                        say('⚠️ Этот ответ не дошёл: на нём чат дважды завис. '
                            'Отправьте его ещё раз (если был большой файл — лучше поменьше).', message.get('message_id'))
                    else:
                        working('updates', 'update', update['update_id'])
                        try:
                            owner_message(message, lambda: state('offset', update['update_id'] + 1))
                        except TelegramError:
                            raise   # Telegram away before the answer was stored: the same answer after the pause
                        except Exception as error:   # a fault of this one answer must not stop the others
                            log('owner message:', type(error).__name__, no_token(error)[:300])
                        finally:
                            working('updates')
                offset = update['update_id'] + 1
                state('offset', offset)   # after each one: a restart does not bring an answer twice
        except Exception as error:
            log('updates:', type(error).__name__, no_token(error)[:300])
            time.sleep(10)


def sender():
    last_cleanup = 0
    while True:
        beat('sender')
        wake.wait(30)
        wake.clear()
        try:
            deliver()
        except Exception as error:
            log('deliver:', type(error).__name__, no_token(error)[:300])
        if time.time() - last_cleanup > 86400:
            last_cleanup = time.time()
            # its own thread: a slow download of the country list must not hold up messages (nor look like a hang)
            if not any(t.name == 'daily' for t in threading.enumerate()):
                threading.Thread(target=daily, name='daily', daemon=True).start()


def daily():
    for job in (geo_update, cleanup):
        try:
            job()
        except Exception as error:
            log(f'{job.__name__}:', type(error).__name__, error)


def cleanup():
    """Conversations silent for KEEP_DAYS go away with their files."""
    old = [r[0] for r in q('SELECT id FROM threads WHERE active < ?', int(time.time()) - KEEP_DAYS * 86400)]
    for thread in old:
        for (fid,) in q('SELECT id FROM files WHERE thread = ?', thread):
            try:
                os.remove(os.path.join(FILES_DIR, fid))
            except OSError:
                pass
        for table in ('messages', 'files', 'tg', 'push'):
            run(f'DELETE FROM {table} WHERE thread = ?', thread)
        run('DELETE FROM threads WHERE id = ?', thread)


# -- Browser notifications (Web Push: RFC 8291 encryption, RFC 8292 VAPID) -----

def b64d(text):
    return base64.urlsafe_b64decode(text + '=' * (-len(text) % 4))


def b64e(data):
    return base64.urlsafe_b64encode(data).rstrip(b'=').decode()


def push_ready():
    return bool(VAPID_PRIVATE and VAPID_PUBLIC)


# Browsers' own push services. Only these are posted to: a visitor-chosen host could later re-point
# its DNS (or redirect) into private networks after the check below has passed.
PUSH_HOSTS = ('fcm.googleapis.com', '.push.services.mozilla.com', '.notify.windows.com', '.push.apple.com')


def push_host_ok(host):
    host = (host or '').lower().rstrip('.')
    return any(host == h.lstrip('.') or (h.startswith('.') and host.endswith(h)) for h in PUSH_HOSTS)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None   # a push service never needs to send us elsewhere


push_opener = urllib.request.build_opener(NoRedirect)


def push_endpoint_ok(endpoint):
    """Only a browser's https push service on the internet: the server must not be made to post into private networks."""
    url = urlsplit(endpoint)
    if url.scheme != 'https' or not url.hostname or url.port not in (None, 443) or len(endpoint) > 1000:
        return False
    if not push_host_ok(url.hostname):
        return False
    try:
        ipaddress.ip_address(url.hostname)
        return False   # push services always have a name
    except ValueError:
        pass
    try:
        addresses = {info[4][0] for info in socket.getaddrinfo(url.hostname, 443, proto=socket.IPPROTO_TCP)}
    except OSError:
        return False
    return all(ipaddress.ip_address(a.split('%')[0]).is_global for a in addresses)


def push_encrypt(p256dh, auth, plaintext):
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    from cryptography.hazmat.primitives.kdf.hkdf import HKDF

    def hkdf(salt, ikm, info, length):
        return HKDF(algorithm=hashes.SHA256(), length=length, salt=salt, info=info).derive(ikm)

    browser_public = b64d(p256dh)
    own = ec.generate_private_key(ec.SECP256R1())
    own_public = own.public_key().public_bytes(serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)
    shared = own.exchange(ec.ECDH(), ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), browser_public))
    ikm = hkdf(b64d(auth), shared, b'WebPush: info\x00' + browser_public + own_public, 32)
    salt = os.urandom(16)
    key = hkdf(salt, ikm, b'Content-Encoding: aes128gcm\x00', 16)
    nonce = hkdf(salt, ikm, b'Content-Encoding: nonce\x00', 12)
    sealed = AESGCM(key).encrypt(nonce, plaintext + b'\x02', None)
    return salt + (4096).to_bytes(4, 'big') + bytes([len(own_public)]) + own_public + sealed


def vapid(endpoint):
    from cryptography.hazmat.primitives import hashes
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

    url = urlsplit(endpoint)
    head = b64e(json.dumps({'typ': 'JWT', 'alg': 'ES256'}).encode())
    claims = b64e(json.dumps({'aud': f'{url.scheme}://{url.netloc}', 'exp': int(time.time()) + 12 * 3600,
                              'sub': 'https://somov.org'}).encode())
    key = ec.derive_private_key(int.from_bytes(b64d(VAPID_PRIVATE), 'big'), ec.SECP256R1())
    r, s = decode_dss_signature(key.sign(f'{head}.{claims}'.encode(), ec.ECDSA(hashes.SHA256())))
    return f'vapid t={head}.{claims}.{b64e(r.to_bytes(32, "big") + s.to_bytes(32, "big"))}, k={VAPID_PUBLIC}'


def push(thread, text, fid):
    """Tells the visitor's browsers that the owner answered. Gone subscriptions are forgotten."""
    if not push_ready():
        return
    subscriptions = q('SELECT endpoint, p256dh, auth FROM push WHERE thread = ?', thread)
    if not subscriptions:
        return
    lang = (q('SELECT lang FROM threads WHERE id = ?', thread) or [('en',)])[0][0]
    photo = bool(fid) and bool(q('SELECT 1 FROM files WHERE id = ? AND image = 1', fid))
    if not text:
        text = ('📷 Фото' if photo else '📎 Файл') if lang == 'ru' else ('📷 Photo' if photo else '📎 File')
    body = json.dumps({'title': 'somov', 'body': text[:180] + ('…' if len(text) > 180 else '')},
                      ensure_ascii=False).encode()
    for endpoint, p256dh, auth in subscriptions:
        url = urlsplit(endpoint)
        if url.scheme != 'https' or url.port not in (None, 443) or not push_host_ok(url.hostname):
            run('DELETE FROM push WHERE endpoint = ?', endpoint)   # saved before the host list existed
            continue
        try:
            request = urllib.request.Request(endpoint, push_encrypt(p256dh, auth, body), {
                'Content-Encoding': 'aes128gcm', 'Content-Type': 'application/octet-stream',
                'TTL': '86400', 'Urgency': 'high', 'Authorization': vapid(endpoint)})
            push_opener.open(request, timeout=20).close()
        except urllib.error.HTTPError as error:
            if error.code in (404, 410):
                run('DELETE FROM push WHERE endpoint = ?', endpoint)
            else:
                log('push:', error.code, urlsplit(endpoint).hostname)
        except Exception as error:
            log('push:', type(error).__name__, urlsplit(endpoint).hostname)


def subscribe(visitor, data):
    if not push_ready() or not isinstance(data, dict) or not q('SELECT 1 FROM threads WHERE id = ?', visitor):
        return False
    endpoint, keys = str(data.get('endpoint', '')), data.get('keys') or {}
    try:
        p256dh, auth = str(keys['p256dh']), str(keys['auth'])
        if len(b64d(p256dh)) != 65 or len(b64d(auth)) != 16:
            return False
    except (KeyError, TypeError, ValueError):
        return False
    if not push_endpoint_ok(endpoint):
        return False
    with lock:
        db.execute('INSERT OR REPLACE INTO push (endpoint, thread, p256dh, auth, t) VALUES (?, ?, ?, ?, ?)',
                   (endpoint, visitor, p256dh, auth, int(time.time())))
        # at most 5 browsers per conversation: the oldest go
        db.execute('DELETE FROM push WHERE thread = ? AND endpoint NOT IN '
                   '(SELECT endpoint FROM push WHERE thread = ? ORDER BY t DESC LIMIT 5)', (visitor, visitor))
        db.commit()
    return True


# -- "We got your question" letter -------------------------------------------

LETTER = {
    'ru': ('Подтвердите почту — somov.org',
           'Здравствуйте!\n\n'
           'Мы получили ваш вопрос в чате на somov.org и ответим в ближайшее время. Чтобы ответ пришёл и на эту '
           'почту, подтвердите её:\n{link}\n\n'
           'Ответ в любом случае появится в чате на сайте (в том же браузере): https://somov.org/#chat\n\n'
           'Если вы ничего не писали на somov.org, просто не обращайте внимания на это письмо — больше писем не будет.\n\n'
           '— somov\nhttps://somov.org\n'),
    'en': ('Confirm your email — somov.org',
           'Hello!\n\n'
           'We got your question in the chat on somov.org and will answer soon. For the answer to come to this email '
           'too, please confirm it:\n{link}\n\n'
           'The answer will appear in the chat on the site anyway (in the same browser): https://somov.org/#chat\n\n'
           'If you did not write anything on somov.org, please ignore this email — no more emails will come.\n\n'
           '— somov\nhttps://somov.org\n'),
}
CONFIRM_BUBBLES = {
    'ru': ('Здравствуйте! Мы получили ваш вопрос в чате на somov.org и ответим в ближайшее время.<br><br>'
           'Чтобы ответ пришёл и на эту почту, <b style="color:#14171c">подтвердите её</b>. В чате на сайте он появится в любом случае.',
           'Если вы ничего не писали на somov.org, просто не обращайте внимания на это письмо — больше писем не будет.',
           'Подтвердить почту', ''),
    'en': ('Hello! We got your question in the chat on somov.org and will answer soon.<br><br>'
           'For the answer to come to this email too, please <b style="color:#14171c">confirm it</b>. It will appear in the chat on the site anyway.',
           'If you did not write anything on somov.org, please ignore this email — no more emails will come.',
           'Confirm email', ''),
}
# The same letter when the email was left before any question
LETTER_EARLY = {
    'ru': ('Подтвердите почту — somov.org',
           'Здравствуйте!\n\n'
           'Вы оставили эту почту в чате на somov.org. Подтвердите её, чтобы ответы на ваши вопросы приходили и сюда:\n'
           '{link}\n\n'
           'Чат на сайте (в том же браузере): https://somov.org/#chat\n\n'
           'Если вы ничего не делали на somov.org, просто не обращайте внимания на это письмо — больше писем не будет.\n\n'
           '— somov\nhttps://somov.org\n'),
    'en': ('Confirm your email — somov.org',
           'Hello!\n\n'
           'You left this email in the chat on somov.org. Confirm it for the answers to your questions to come here too:\n'
           '{link}\n\n'
           'The chat on the site (in the same browser): https://somov.org/#chat\n\n'
           'If you did nothing on somov.org, please ignore this email — no more emails will come.\n\n'
           '— somov\nhttps://somov.org\n'),
}
CONFIRM_EARLY = {
    'ru': ('Здравствуйте! Вы оставили эту почту в чате на somov.org.<br><br>'
           'Подтвердите её — и ответы на ваши вопросы будут приходить и сюда, а не только в чат на сайте.',
           'Если вы ничего не делали на somov.org, просто не обращайте внимания на это письмо — больше писем не будет.',
           'Подтвердить почту', ''),
    'en': ('Hello! You left this email in the chat on somov.org.<br><br>'
           'Confirm it, and the answers to your questions will come here too, not only to the chat on the site.',
           'If you did nothing on somov.org, please ignore this email — no more emails will come.',
           'Confirm email', ''),
}
mail_hits = {}     # hash of IP -> [times]
mail_all = []      # times of all letters


def mail_allowed(ip):
    now = time.time()
    key = hashlib.sha256((salt + 'mail' + ip).encode()).hexdigest()[:24]
    with lock:
        mine = [t for t in mail_hits.get(key, []) if now - t < 86400]
        mail_all[:] = [t for t in mail_all if now - t < 86400]
        if len(mine) >= MAIL_PER_IP or len(mail_all) >= MAIL_PER_DAY:
            mail_hits[key] = mine
            return False
        mine.append(now)
        mail_all.append(now)
        mail_hits[key] = mine
        return True


UNSUB_URL = 'https://dl.somov.org/api/chat/unsubscribe?t='
UNSUB_TEXT = {'ru': 'Больше не присылать письма об этой переписке: ', 'en': 'Stop emails about this conversation: '}


def unsub_link(thread):
    token = (q('SELECT unsub FROM threads WHERE id = ?', thread) or [('',)])[0][0]
    if not token:
        token = secrets.token_urlsafe(18)
        run('UPDATE threads SET unsub = ? WHERE id = ?', token, thread)
    return UNSUB_URL + token


FONT = "-apple-system,'Segoe UI',Roboto,Helvetica,Arial,sans-serif"
HTML_TEXT = {
    'ru': {'open': 'Открыть чат', 'reply': 'Или ответить можно прямо на это письмо', 'unsub': 'Больше не присылать письма'},
    'en': {'open': 'Open the chat', 'reply': 'Or reply right to this email', 'unsub': 'Stop these emails'},
}


def html_text(text):
    """Escaped text with line breaks and clickable links."""
    out = html.escape(text).replace('\n', '<br>')
    return re.sub(r'(https?://[^\s<]+[^\s<.,;:!?)])',
                  r'<a href="\1" style="color:#2563eb;text-decoration:none">\1</a>', out)


def bubble(inner, note=False):
    """One message from somov on the left, like in the chat window; note=True: a quiet line under it."""
    if note:
        return (f'<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td '
                f'style="padding:10px 4px 0;color:#8b919a;font:13px/1.5 {FONT}">{inner}</td></tr></table>')
    return (f'<table role="presentation" cellpadding="0" cellspacing="0" style="margin:0 0 6px"><tr>'
            f'<td bgcolor="#eef1f5" style="background:#eef1f5;border-radius:18px 18px 18px 6px;padding:10px 14px;'
            f'color:#14171c;font:15px/1.55 {FONT};max-width:400px">{inner}</td></tr></table>')


def letter_html(lang, subject, bubbles, unsub, chat=True, action=None):
    """The whole letter: a white card with the chat header, the bubbles, a button to the chat and a quiet footer.
    Light, like the letters of messengers: on Gmail's white page a dark block looks heavy, and mail apps darken
    a light letter themselves in their dark mode. Tables and inline styles only: all mail apps show them the same."""
    t = HTML_TEXT['ru' if lang == 'ru' else 'en']
    sub = {'ru': 'чат на сайте', 'en': 'chat on the site'}['ru' if lang == 'ru' else 'en']
    href, label, hint = action or ('https://somov.org/#chat', t['open'], t['reply'])
    button = (f'<a href="{href}" style="display:inline-block;padding:12px 28px;border-radius:999px;'
              f'background:#2563eb;color:#ffffff;font:600 14px/1 {FONT};text-decoration:none">{label}</a>'
              + (f'<div style="padding-top:12px;color:#8b919a;font:13px/1.4 {FONT}">{hint}</div>' if hint else '')
              if chat or action else f'<div style="color:#8b919a;font:13px/1.4 {FONT}">{hint}</div>')
    # The site name is a link styled grey on purpose: as plain text Gmail turns it into a blue underlined link itself
    site = '<a href="https://somov.org" style="color:#9aa0a6;text-decoration:none">somov.org</a>'
    unsub_line = (f' &nbsp;·&nbsp; <a href="{unsub}" style="color:#9aa0a6;text-decoration:underline">{t["unsub"]}</a>'
                  if unsub else '')
    return f"""<!doctype html>
<html lang="{lang}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light dark"><meta name="supported-color-schemes" content="light dark"><title>{html.escape(subject)}</title></head>
<body style="margin:0;padding:0;background:#f4f5f7" bgcolor="#f4f5f7">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="#f4f5f7" style="background:#f4f5f7"><tr>
<td align="center" style="padding:32px 12px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="#ffffff"
 style="max-width:460px;background:#ffffff;border:1px solid #e6e8eb;border-radius:20px;border-collapse:separate">
<tr><td style="padding:20px 22px 16px;border-bottom:1px solid #f0f1f3">
<table role="presentation" cellpadding="0" cellspacing="0"><tr>
<td width="38" height="38" align="center" valign="middle" bgcolor="#6d6cf2"
 style="width:38px;height:38px;border-radius:19px;background:#6d6cf2;background-image:linear-gradient(135deg,#3a8dff,#a855f7);color:#ffffff;font:700 16px/38px {FONT}">S</td>
<td style="padding-left:12px"><div style="color:#14171c;font:600 15px/1.3 {FONT}">somov</div>
<div style="color:#8b919a;font:13px/1.3 {FONT}">{sub}</div></td>
</tr></table></td></tr>
<tr><td style="padding:22px 22px 8px">{''.join(bubbles)}</td></tr>
<tr><td align="center" style="padding:18px 22px 26px">{button}</td></tr>
</table>
<div style="padding-top:18px;color:#9aa0a6;font:12px/1.5 {FONT}">{site}{unsub_line}</div>
</td></tr></table></body></html>"""


def visitor_letter(thread, lang, contact, subject, body, unsub=True):
    """A letter to the visitor, with the unsubscribe line and the headers mail apps show as their own button."""
    letter = EmailMessage()
    if not unsub:   # a plain answer to someone who wrote to me@somov.org
        letter['From'] = formataddr(('somov', MAIL_FROM))
        letter['To'] = contact
        letter['Subject'] = subject
        letter['Message-ID'] = make_msgid(domain='somov.org')
        letter.set_content(f'{body}\n\n—\nsomov\nhttps://somov.org\n')
        return letter
    link = unsub_link(thread)
    letter['From'] = formataddr(('somov', MAIL_FROM))
    letter['To'] = contact
    letter['Subject'] = subject
    letter['Reply-To'] = MAIL_FROM
    letter['Message-ID'] = make_msgid(domain='somov.org')
    letter['List-Unsubscribe'] = f'<{link}>'
    letter['List-Unsubscribe-Post'] = 'List-Unsubscribe=One-Click'
    letter.set_content(f'{body}\n\n{UNSUB_TEXT["ru" if lang == "ru" else "en"]}{link}\n')
    return letter


def unsubscribe(token, really):
    """(language, state) of an unsubscribe link: 'bad', 'ready' (GET) or 'done'."""
    if not re.fullmatch(r'[A-Za-z0-9_-]{20,40}', token or ''):
        return 'en', 'bad'
    row = q('SELECT id, n, lang, nomail, contact FROM threads WHERE unsub = ?', token)
    if not row:
        return 'en', 'bad'
    thread, n, lang, nomail, contact = row[0]
    if not really:
        return lang, 'done' if nomail else 'ready'
    if not nomail:
        run('UPDATE threads SET nomail = 1 WHERE id = ?', thread)

        def tell():
            try:
                who = f' {contact}' if contact else ''
                sent = say(f'📭 #{n}: посетитель{who} отписался от писем (чат на сайте работает)')
                run('INSERT OR REPLACE INTO tg (msg, thread) VALUES (?, ?)', sent['message_id'], thread)
            except RuntimeError as error:
                log('unsubscribe note:', error)
        threading.Thread(target=tell, daemon=True).start()
    return lang, 'done'


UNSUB_PAGE = {
    'ru': {'title': 'Письма от somov.org', 'ready': 'Больше не присылать письма об этой переписке?',
           'button': 'Не присылать', 'done': 'Готово: писем больше не будет. Чат на сайте работает как прежде.',
           'bad': 'Ссылка устарела или неверна.'},
    'en': {'title': 'Emails from somov.org', 'ready': 'Stop emails about this conversation?',
           'button': 'Stop emails', 'done': 'Done: no more emails. The chat on the site works as before.',
           'bad': 'The link is old or wrong.'},
}


def unsub_page(lang, stage, texts=None, nonce=''):
    """nonce: the page sends its form by itself (one click in the letter is enough). Link scanners of mail services
    open links but do not run scripts, so they cannot confirm anything; without scripts the button is shown."""
    t = (texts or UNSUB_PAGE)['ru' if lang == 'ru' else 'en']
    action = ('<form method="post"><button type="submit">' + t['button'] + '</button></form>') if stage == 'ready' else ''
    if stage == 'ready' and nonce:
        action = (f'<form id="go" method="post"><noscript><button type="submit">{t["button"]}</button></noscript></form>'
                  f'<script nonce="{nonce}">document.getElementById("go").submit()</script>')
        stage = 'auto'
    if stage == 'done' and nonce and 'close' in t:
        action = (f'<button type="button" id="close">{t["close"]}</button>'
                  f'<script nonce="{nonce}">var b=document.getElementById("close");b.addEventListener("click",function(){{'
                  f'window.close();setTimeout(function(){{b.textContent={json.dumps(t["closed"])};b.disabled=true;'
                  f'b.style.opacity=".6";b.style.cursor="default"}},300)}})</script>')
    return f"""<!doctype html><html lang="{lang}"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><meta name="robots" content="noindex">
<title>{t['title']}</title><style>
body{{margin:0;min-height:100vh;display:grid;place-items:center;background:#0f1115;color:#f0f2f5;
font:16px/1.5 system-ui,-apple-system,"Segoe UI",sans-serif}}
main{{max-width:360px;padding:28px 24px;margin:16px;border:1px solid rgb(255 255 255/.11);border-radius:16px;
background:#171a21;text-align:center}}p{{margin:0 0 18px}}a{{color:#8fb4ff}}
button{{padding:10px 22px;border:0;border-radius:999px;background:#2563eb;color:#fff;font:inherit;font-weight:600;cursor:pointer}}
</style></head><body><main><p>{t[stage]}</p>{action}<p style="margin:18px 0 0;font-size:14px">
<a href="https://somov.org/">somov.org</a></p></main></body></html>"""


VERIFY_URL = 'https://dl.somov.org/api/chat/verify?t='
VERIFY_PAGE = {
    'ru': {'title': 'Подтверждение почты — somov.org', 'ready': 'Подтвердить эту почту для ответов из чата на somov.org?',
           'button': 'Подтвердить', 'auto': 'Подтверждаем почту…',
           'done': 'Готово: почта подтверждена. Ответы будут приходить на эту почту и в чат на сайте. Эту вкладку можно закрыть.',
           'close': 'Закрыть вкладку', 'closed': 'Закройте вкладку вручную',
           'bad': 'Ссылка устарела или неверна.'},
    'en': {'title': 'Email confirmation — somov.org', 'ready': 'Confirm this email for answers from the chat on somov.org?',
           'button': 'Confirm', 'auto': 'Confirming your email…',
           'done': 'Done: the email is confirmed. Answers will come to this email and to the chat on the site. You can close this tab.',
           'close': 'Close the tab', 'closed': 'Please close the tab yourself',
           'bad': 'The link is old or wrong.'},
}


def verify(token, really):
    """(language, state) of a confirmation link: 'bad', 'ready' (GET, a page with a button) or 'done' (POST)."""
    if not re.fullmatch(r'[A-Za-z0-9_-]{20,40}', token or ''):
        return 'en', 'bad'
    row = q('SELECT id, n, lang, mailed, verified FROM threads WHERE vtoken = ?', token)
    if not row:
        return 'en', 'bad'
    thread, n, lang, mailed, verified = row[0]
    if not really:
        return lang, 'done' if verified.lower() == mailed.lower() else 'ready'
    if verified.lower() != mailed.lower():
        # the address the letter went to: only its mailbox could open the link
        run('UPDATE threads SET verified = ?, nomail = 0 WHERE id = ?', mailed, thread)

        def tell():
            try:
                sent = say(f'✅ #{n}: почта {mailed} подтверждена — ответы будут приходить и туда')
                run('INSERT OR REPLACE INTO tg (msg, thread) VALUES (?, ?)', sent['message_id'], thread)
            except RuntimeError as error:
                log('verify note:', error)
        threading.Thread(target=tell, daemon=True).start()
    return lang, 'done'


def send_letter(letter):
    try:
        with smtplib.SMTP('smtp.gmail.com', 587, timeout=60) as smtp:
            smtp.starttls()
            smtp.login(SMTP_USER, SMTP_PASSWORD)
            smtp.send_message(letter)
        return True
    except (smtplib.SMTPException, OSError) as error:
        log('mail:', type(error).__name__, str(error)[:160])
        return False


REPLY = {
    'ru': ('Ответ на ваш вопрос — somov.org',
           'Ответить можно прямо на это письмо или в чате на сайте (в том же браузере): https://somov.org/#chat'),
    'en': ('Answer to your question — somov.org',
           'You can reply to this email or in the chat on the site (in the same browser): https://somov.org/#chat'),
}


def reply_letter(thread, text, fid):
    """The owner's answer, also by email when the visitor left one (the answer is the owner's, so no limits)."""
    if not (SMTP_USER and SMTP_PASSWORD):
        return
    row = q('SELECT n, contact, lang, nomail, verified, mail FROM threads WHERE id = ?', thread)
    if not row or not EMAIL_RE.match(row[0][1]):
        return
    n, contact, lang, nomail, verified, by_mail = row[0]
    if not by_mail and verified.lower() != contact.lower():
        # typed in the chat but not confirmed from its mailbox: could be anybody's address
        if not state(f'unverified:{thread}:{contact.lower()}'):
            state(f'unverified:{thread}:{contact.lower()}', 1)
            say(f'❔ #{n}: почта {contact} не подтверждена — ответ только в чате на сайте. '
                'Как только посетитель подтвердит её, ответы пойдут и на почту.')
        return
    if nomail:   # say where the answer went, or the owner would think it went by email
        on_site = q("SELECT 1 FROM messages WHERE thread = ? AND owner = 0 AND src = '' LIMIT 1", thread)
        say(f'📭 #{n}: {contact} отписался от писем — ' + (
            'ответ виден только в чате на сайте' if on_site else
            'ответ никуда не ушёл (он писал только на почту). Ответить можно из Gmail'))
        return
    subject, footer = REPLY['ru' if lang == 'ru' else 'en']
    origin = state(f'mailmsgid:{thread}')
    if origin:   # they wrote by email: answer in that email thread, like a person does
        theirs = state(f'mailsubj:{thread}') or ''
        subject = theirs if re.match(r'(?i)(re|ответ)\s*:', theirs) else (f'Re: {theirs}' if theirs else 'Re: somov.org')
        letter = visitor_letter(thread, lang, contact, subject, f'{text}\n\n—\nsomov\nhttps://somov.org')
        letter['In-Reply-To'] = origin
        letter['References'] = ((state(f'mailrefs:{thread}') or '') + ' ' + origin).strip()
    else:
        letter = visitor_letter(thread, lang, contact, subject, f'{text}\n\n—\n{footer}' if text else footer)
    stored = q('SELECT name, mime, size, image FROM files WHERE id = ?', fid) if fid else []
    data = b''
    if stored:
        try:
            with open(os.path.join(FILES_DIR, fid), 'rb') as source:
                data = source.read()
        except OSError as error:
            log('mail file:', error)
            stored = []
    bubbles, cid = [], ''
    if stored:
        name, mime, size, image = stored[0]
        if image:
            cid = make_msgid(domain='somov.org')
            bubbles.append(bubble(f'<img src="cid:{cid[1:-1]}" alt="{html.escape(name)}" width="300" '
                                  f'style="display:block;width:100%;max-width:300px;height:auto;border-radius:11px">'))
        else:
            bubbles.append(bubble(f'📎 <b>{html.escape(name)}</b> <span style="color:#8a96a3">· {size_text(size)}</span>'))
    if text:
        bubbles.append(bubble(html_text(text)))
    letter.add_alternative(letter_html(lang, subject, bubbles, unsub_link(thread)), subtype="html")   # the chat button always
    if stored:
        name, mime, size, image = stored[0]
        main, _, sub = mime.partition('/')
        if cid:   # the picture lives inside the HTML part
            letter.get_body(('html',)).add_related(data, maintype=main, subtype=sub, cid=cid, filename=name)
        else:
            letter.add_attachment(data, maintype=main, subtype=sub or 'octet-stream', filename=name)
    if not send_letter(letter):
        say(f'⚠️ #{n}: не удалось отправить ответ на почту {contact}')
        return
    if not origin and not state(f'mailnote:{thread}'):   # said once per conversation, then quietly
        state(f'mailnote:{thread}', 1)
        sent = say(f'📧 #{n}: ваши ответы в этой переписке дублируются на почту {contact}')
        run('INSERT OR REPLACE INTO tg (msg, thread) VALUES (?, ?)', sent['message_id'], thread)


def confirm_letter(thread, ip):
    """Sends the letter once to an email the visitor left; tells the owner it went out."""
    if not (SMTP_USER and SMTP_PASSWORD):
        return
    row = q('SELECT n, contact, lang, mailed, nomail FROM threads WHERE id = ?', thread)
    if not row:
        return
    n, contact, lang, mailed, nomail = row[0]
    if nomail or not EMAIL_RE.match(contact) or contact.lower() == mailed.lower():
        return
    if not mail_allowed(ip):
        log('mail: limit')
        return
    token = secrets.token_urlsafe(18)
    link = VERIFY_URL + token
    asked = bool(q('SELECT 1 FROM messages WHERE thread = ? AND owner = 0 LIMIT 1', thread))
    texts, bubbles = (LETTER, CONFIRM_BUBBLES) if asked else (LETTER_EARLY, CONFIRM_EARLY)
    subject, body = texts['ru' if lang == 'ru' else 'en']
    letter = visitor_letter(thread, lang, contact, subject, body.format(link=link).rstrip('\n'))
    hello, ignore, label, hint = bubbles['ru' if lang == 'ru' else 'en']
    letter.add_alternative(letter_html(lang, subject, [bubble(hello), bubble(ignore, note=True)],
                                       unsub_link(thread), action=(link, label, hint)), subtype='html')
    letter['Auto-Submitted'] = 'auto-replied'
    if not send_letter(letter):
        return
    run('UPDATE threads SET mailed = ?, vtoken = ? WHERE id = ?', contact, token, thread)
    if not asked:
        return   # the owner hears of this conversation with its first message
    try:
        sent = say(f'📧 #{n}: на {contact} отправлено письмо для подтверждения почты')
        run('INSERT OR REPLACE INTO tg (msg, thread) VALUES (?, ?)', sent['message_id'], thread)
    except RuntimeError as error:
        log('mail note:', error)


def letter_later(thread, ip):
    threading.Thread(target=confirm_letter, args=(thread, ip), daemon=True).start()


# -- Mail to me@somov.org -> Telegram (Gmail IMAP, read-only) ----------------

NOT_PERSON = re.compile(r'^(no-?reply|do-?not-?reply|mailer-daemon|postmaster|bounces?|notifications?|notify|alerts?|'
                        r'newsletters?|news|digest|marketing|promo)([+._-].*)?$', re.I)
QUOTE_RULE = re.compile(r'^[-_=]{4,}$')
QUOTE_HEADER = re.compile(r'^(from|to|subject|sent|date|от|кому|тема|отправлено|дата)\s*:', re.I)
QUOTE_START = re.compile(r'^(On .{5,200} wrote:|.{0,80}\d{4}.{0,80}<[^>\s]+@[^>\s]+>.{0,20}:|'
                         r'-{2,} ?(Original Message|Исходное сообщение|Пересылаемое сообщение|Forwarded message) ?-{2,})\s*$',
                         re.I)


def not_person(letter, sender):
    """Why a letter is not from a person ('' when it is). Only sure signs: better to bring one ad than lose a person."""
    if letter.get('List-Unsubscribe') or letter.get('List-Id') or letter.get('List-Post'):
        return 'рассылка'
    if (letter.get('Precedence') or '').strip().lower() in ('bulk', 'list', 'junk'):
        return 'рассылка'
    if (letter.get('Auto-Submitted') or 'no').strip().lower() != 'no':
        return 'автоответ'
    if NOT_PERSON.match(sender.split('@')[0]):
        return 'служебный адрес'
    return ''


def letter_text(letter):
    """Plain text of a letter, without the quoted earlier letters."""
    part = letter.get_body(preferencelist=('plain', 'html'))
    if part is None:
        return ''
    try:
        text = part.get_content()
    except (LookupError, ValueError):
        text = part.get_payload(decode=True).decode('utf-8', 'replace')
    if part.get_content_type() == 'text/html':
        text = re.sub(r'(?is)<(script|style|head)\b.*?</\1>', '', text)
        text = re.sub(r'(?is)<blockquote.*', '', text)   # the quoted earlier letters
        text = re.sub(r'(?i)<br\s*/?>|</(p|div|li|tr|h\d)>', '\n', text)
        text = html.unescape(re.sub(r'<[^>]+>', '', text)).replace('\xa0', ' ')
    lines = []
    source = text.replace('\r\n', '\n').split('\n')
    for i, line in enumerate(source):
        bare = line.strip()
        if line.startswith('>') or QUOTE_START.match(bare):
            break
        # Yandex, Mail.ru and others: a line of dashes, or a block of the old letter's headers (two such lines in a
        # row: a single "Тема: ..." line can be the person's own words)
        following = next((x.strip() for x in source[i + 1:] if x.strip()), '')
        if lines and (QUOTE_RULE.match(bare) or (QUOTE_HEADER.match(bare) and QUOTE_HEADER.match(following))):
            break
        lines.append(line.rstrip())
    return re.sub(r'\n{3,}', '\n\n', '\n'.join(lines)).strip()


def site_thread(sender):
    """The site chat whose visitor confirmed this address from its mailbox (the link in the confirmation letter),
    or None. Only a confirmed address: the contact field alone is typed by the visitor and could be anybody's."""
    row = q("SELECT id, n FROM threads WHERE mail = 0 AND verified != '' AND lower(verified) = ? AND lower(contact) = ? "
            'ORDER BY active DESC LIMIT 1', sender.lower(), sender.lower())
    return (row[0][0], row[0][1]) if row else None


def mail_thread(sender, text):
    """The mail conversation of this address, or a new one. Not a site chat (see site_thread for that):
    a mail conversation's id is never given to any browser."""
    row = q('SELECT id, n FROM threads WHERE lower(contact) = ? AND mail = 1 ORDER BY active DESC LIMIT 1',
            sender.lower())
    if row:
        return row[0][0], row[0][1], False
    thread, now = secrets.token_hex(16), int(time.time())
    lang = 'ru' if re.search('[а-яё]', text, re.I) else 'en'
    with lock:
        n = db.execute('SELECT COALESCE(MAX(n), 0) + 1 FROM threads').fetchone()[0]
        db.execute('INSERT INTO threads (id, n, contact, lang, created, active, mail) VALUES (?, ?, ?, ?, ?, ?, 1)',
                   (thread, n, sender, lang, now, now))
        db.commit()
    return thread, n, True


def bring_letter(raw, said=lambda: None):
    """`said` is called once the text is in Telegram: from then on the letter must not be brought again."""
    letter = email.message_from_bytes(raw, policy=email_policy)
    name, sender = parseaddr(str(letter.get('From', '')))
    sender = sender.strip()
    own = str(letter.get('Message-ID', '')).strip().endswith('@somov.org>') or MAIL_FROM.lower() in str(letter.get('From', '')).lower()
    if not sender or own or sender.lower() in (MAIL_FROM.lower(), SMTP_USER.lower()):
        return   # our own letters (all made here carry @somov.org Message-IDs): copies of the chat, answers
    if not_person(letter, sender):
        return   # stays in Gmail; the owner asked for no summaries in Telegram
    subject = str(letter.get('Subject', '') or '').strip()
    text = letter_text(letter)
    joined = site_thread(sender)
    thread, n, new = (joined[0], joined[1], False) if joined else mail_thread(sender, f'{subject} {text}')
    msgid = str(letter.get('Message-ID', '') or '').strip()
    if msgid:
        state(f'mailmsgid:{thread}', msgid)
        state(f'mailrefs:{thread}', str(letter.get('References', '') or '').strip()[-900:])
    state(f'mailsubj:{thread}', subject[:200])
    now = int(time.time())
    who = f'{name} <{sender}>' if name else sender
    head = f'📨 #{n} · письмо' + (' · новый собеседник' if new else '')
    body = '\n'.join(x for x in (head, f'От: {who}', f'Тема: {subject}' if subject else '', '', text) if x is not None)
    ids = []
    try:
        ids.append(say(body.strip()[:4000])['message_id'])
    except RuntimeError as error:
        log('mail to telegram:', error)
        return False
    said()
    run('INSERT INTO messages (thread, owner, text, page, t, sent, src) VALUES (?, 0, ?, ?, ?, 1, ?)',
        thread, (text if joined or not subject else f'{subject}\n\n{text}')[:MAX_TEXT * 2], 'email', now, 'mail')
    for part in letter.iter_attachments():
        data = part.get_payload(decode=True) or b''
        if not data or len(data) > OWNER_FILE or files_total() + len(data) > FILES_TOTAL:
            continue
        fname = part.get_filename() or 'file'
        fid = store_file(thread, fname, data)
        if not fid:
            continue
        stored =q('SELECT name, mime, image FROM files WHERE id = ?', fid)[0]
        run('INSERT INTO messages (thread, owner, text, page, t, sent, src, file) VALUES (?, 0, ?, ?, ?, 1, ?, ?)',
            thread, '', 'email', now, 'mail', fid)
        try:
            if stored[2]:
                sent = tg_upload('sendPhoto', 'photo', stored[0], data, stored[1], chat_id=OWNER, caption=f'📎 #{n}')
            else:
                sent = tg_upload('sendDocument', 'document', stored[0], data, stored[1], chat_id=OWNER, caption=f'📎 #{n}')
            ids.append(sent['message_id'])
        except RuntimeError as error:
            log('mail file to telegram:', error)
    for mid in ids:
        run('INSERT OR REPLACE INTO tg (msg, thread) VALUES (?, ?)', mid, thread)
    run('UPDATE threads SET active = ?, nomail = 0 WHERE id = ?', now, thread)
    return True


def mailbox():
    """Every minute: new letters to me@somov.org in the Gmail inbox. Gmail marks nothing: the box is opened read-only
    and bodies are read with PEEK. The first run only remembers where the inbox is, so old mail is not brought."""
    while True:
        beat('mailbox')
        time.sleep(60)
        if not (SMTP_USER and SMTP_PASSWORD):
            continue
        try:
            box = imaplib.IMAP4_SSL('imap.gmail.com', 993, timeout=60)
            try:
                box.login(SMTP_USER, SMTP_PASSWORD)
                box.select('INBOX', readonly=True)
                validity = box.response('UIDVALIDITY')[1][0].decode()
                last = int(state('mailuid') or 0) if state('mailvalidity') == validity else 0
                found = box.uid('SEARCH', None, 'X-GM-RAW', f'"to:{MAIL_FROM}"')[1][0].split()
                uids = sorted(int(u) for u in found)
                if not last:   # first look (or Gmail renumbered the box): start from now on
                    state('mailvalidity', validity)
                    state('mailuid', uids[-1] if uids else 1)
                    continue
                for uid in [u for u in uids if u > last][:20]:
                    beat('mailbox')
                    if hung('letter', uid) or letter_errors.get(uid, 0) >= 3:   # it must not stop the others
                        log(f'letter {uid} skipped')
                        say(f'⚠️ Письмо на {MAIL_FROM} не удалось переслать сюда: посмотрите его в Gmail.')
                        state('mailuid', uid)   # only once the owner was told (say raises otherwise)
                        continue
                    raw = box.uid('FETCH', str(uid), '(BODY.PEEK[])')[1][0][1]   # a failure here is the network's
                    working('mailbox', 'letter', uid)
                    told = []
                    try:
                        brought = bring_letter(raw, lambda: (state('mailuid', uid), told.append(1)))
                    except Exception as error:
                        if not told:
                            letter_errors[uid] = letter_errors.get(uid, 0) + 1   # a fault of this letter: counted
                            raise
                        log('letter after its text:', type(error).__name__, error)   # not brought twice
                        try:
                            say('⚠️ Письмо выше переслано не полностью: посмотрите его в Gmail.')
                        except RuntimeError:
                            pass
                        continue
                    finally:
                        working('mailbox')
                    if brought is False:
                        break   # Telegram is unreachable: try this letter again next minute
                    state('mailuid', uid)
                    letter_errors.pop(uid, None)
            finally:
                try:
                    box.logout()
                except Exception:
                    pass
        except Exception as error:
            log('mailbox:', type(error).__name__, str(error)[:160])


letter_errors = {}   # uid -> faults of the letter itself (not of IMAP or Telegram), since this start


# -- Rate limits (salted hashes of IPs, in memory only) -------------------------

salt = secrets.token_hex(16)
hits = {}          # hash -> [(time, bytes)] of messages in the last day
everybody = []     # times of all messages in the last day


def allowed(ip, size=0):
    now = time.time()
    key = hashlib.sha256((salt + ip).encode()).hexdigest()[:24]
    with lock:
        recent = [h for h in hits.get(key, []) if now - h[0] < 86400]
        everybody[:] = [t for t in everybody if now - t < 86400]
        hits[key] = recent
        if (len(everybody) >= ALL_PER_DAY or len(recent) >= PER_DAY
                or sum(now - t < 60 for t, _ in recent) >= PER_MINUTE
                or sum(b for _, b in recent) + size > BYTES_PER_DAY):
            return False
        recent.append((now, size))
        everybody.append(now)
        if len(hits) > 50000:
            for k in [k for k, v in hits.items() if not v or now - v[-1][0] > 86400]:
                del hits[k]
        return True


# -- HTTP -------------------------------------------------------------------

def clean(value, limit):
    text = str(value or '').replace('\r\n', '\n').replace('\r', '\n')
    text = re.sub(r'[\x00-\x08\x0b-\x1f\x7f]', '', text)
    return re.sub(r'\n{4,}', '\n\n\n', text).strip()[:limit]


def file_view(fid, name, size, image):
    return {'id': fid, 'name': name, 'size': size, 'image': bool(image)} if fid else None


def thread_view(visitor, after):
    thread = q('SELECT contact, verified FROM threads WHERE id = ?', visitor)
    if not thread:
        return {'messages': [], 'contact': False, 'verified': False}
    confirmed = bool(thread[0][0]) and thread[0][0].lower() == thread[0][1].lower()
    # Letters (src 'mail') get into a chat only from its confirmed address (site_thread); shown only while it is so
    rows = q('SELECT m.id, m.owner, m.text, m.t, f.id, f.name, f.size, f.image FROM messages m '
             "LEFT JOIN files f ON f.id = m.file WHERE m.thread = ? AND m.id > ? AND (m.src = '' OR ?) "
             'ORDER BY m.id LIMIT 500', visitor, after, int(confirmed))
    return {'messages': [{'id': i, 'owner': bool(o), 'text': x, 't': t, 'file': file_view(fid, name, size, image)}
                         for i, o, x, t, fid, name, size, image in rows],
            'contact': bool(thread[0][0]),
            # the address in the chat is confirmed from its mailbox: answers also go there
            'verified': bool(thread[0][0]) and thread[0][0].lower() == thread[0][1].lower()}


def add_message(visitor, text, page, contact, lang, fid='', cc=''):
    """Stores a visitor message, starting the conversation if it is the first one."""
    now = int(time.time())
    with lock:
        if not db.execute('SELECT 1 FROM threads WHERE id = ?', (visitor,)).fetchone():
            n = db.execute('SELECT COALESCE(MAX(n), 0) + 1 FROM threads').fetchone()[0]
            db.execute('INSERT INTO threads (id, n, contact, lang, created, active) VALUES (?, ?, ?, ?, ?, ?)',
                       (visitor, n, contact, lang, now, now))
        else:
            db.execute('UPDATE threads SET active = ?, lang = ? WHERE id = ?', (now, lang, visitor))
            if contact:
                db.execute('UPDATE threads SET contact = ? WHERE id = ?', (contact, visitor))
        cur = db.execute('INSERT INTO messages (thread, owner, text, page, t, file, cc) VALUES (?, 0, ?, ?, ?, ?, ?)',
                         (visitor, text, page, now, fid, cc))
        db.commit()
    wake.set()
    return cur.lastrowid, now


def set_contact(visitor, contact, lang='ru'):
    """A visitor left (or changed, or removed) a contact. Before the first message it only starts the conversation
    (the confirmation letter goes at once; the owner hears of it with the first message). After it, the owner is told."""
    row = q('SELECT n, contact FROM threads WHERE id = ?', visitor)
    if not row:
        if not contact:
            return True
        now = int(time.time())
        with lock:
            n = db.execute('SELECT COALESCE(MAX(n), 0) + 1 FROM threads').fetchone()[0]
            db.execute('INSERT INTO threads (id, n, contact, lang, created, active) VALUES (?, ?, ?, ?, ?, ?)',
                       (visitor, n, contact, lang, now, now))
            db.commit()
        return True
    n, old = row[0]
    if contact == old:
        return True
    run('UPDATE threads SET contact = ?, nomail = 0 WHERE id = ?', contact, visitor)
    if not q('SELECT 1 FROM messages WHERE thread = ? AND owner = 0 LIMIT 1', visitor):
        return True   # nothing written yet: the owner will see the contact with the first message

    def tell():
        try:
            sent = say(f'✉️ #{n}: контакт — {contact}' if contact else f'✉️ #{n}: контакт удалён')
            run('INSERT OR REPLACE INTO tg (msg, thread) VALUES (?, ?)', sent['message_id'], visitor)
        except RuntimeError as error:
            log('contact:', error)
    threading.Thread(target=tell, daemon=True).start()
    return True


class Handler(BaseHTTPRequestHandler):
    server_version = 'somov-chat'
    sys_version = ''

    def log_message(self, *args):
        pass   # nginx already logs requests

    def cors(self):
        origin = self.headers.get('Origin', '')
        if origin in ORIGINS:
            self.send_header('Access-Control-Allow-Origin', origin)
            self.send_header('Vary', 'Origin')

    def reply(self, code, data=None):
        body = json.dumps(data if data is not None else {}, ensure_ascii=False).encode()
        self.send_response(code)
        self.cors()
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def page(self, code, html, nonce=''):
        body = html.encode()
        self.send_response(code)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.send_header('Cache-Control', 'no-store')
        script = f" script-src 'nonce-{nonce}';" if nonce else ''
        self.send_header('Content-Security-Policy', f"default-src 'none'; style-src 'unsafe-inline';{script} form-action 'self'")
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        self.send_response(204)
        self.cors()
        self.send_header('Access-Control-Allow-Methods', 'GET, POST')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type')
        self.send_header('Access-Control-Max-Age', '86400')
        self.end_headers()

    def params(self):
        return {k: v[0] for k, v in parse_qs(urlsplit(self.path).query).items()}

    def do_GET(self):
        path = urlsplit(self.path).path
        params = self.params()
        if path == '/api/chat/unsubscribe':
            lang, stage = unsubscribe(params.get('t', ''), False)
            return self.page(200 if stage != 'bad' else 404, unsub_page(lang, stage))
        if path == '/api/chat/verify':
            lang, stage = verify(params.get('t', ''), False)
            nonce = secrets.token_urlsafe(12)
            return self.page(200 if stage != 'bad' else 404, unsub_page(lang, stage, VERIFY_PAGE, nonce), nonce)
        if path == '/api/chat/push-key':
            return self.reply(200, {'key': VAPID_PUBLIC if push_ready() else ''})
        visitor = params.get('v', '')
        if not VISITOR_RE.match(visitor):
            return self.reply(400, {'error': 'visitor'})
        if path == '/api/chat/messages':
            try:
                after = max(0, int(params.get('after', '0')))
            except ValueError:
                after = 0
            return self.reply(200, thread_view(visitor, after))
        match = re.fullmatch(r'/api/chat/file/([0-9a-f]{32})', path)
        row = q('SELECT name, mime, image FROM files WHERE id = ? AND thread = ?', match[1], visitor) if match else []
        if not row:
            return self.reply(404, {'error': 'not found'})
        name, mime, image = row[0]
        try:
            with open(os.path.join(FILES_DIR, match[1]), 'rb') as source:
                data = source.read()
        except OSError:
            return self.reply(404, {'error': 'not found'})
        self.send_response(200)
        # Pictures are shown; everything else is only ever downloaded, and nothing here can run as a page
        self.send_header('Content-Type', mime if image else 'application/octet-stream')
        shown = image and params.get('download') != '1'   # the Download button of the photo viewer asks for a file
        self.send_header('Content-Disposition', f"{'inline' if shown else 'attachment'}; filename*=UTF-8''{quote(name)}")
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Content-Security-Policy', "default-src 'none'; sandbox")
        self.send_header('Cache-Control', 'private, max-age=604800')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def body(self, limit):
        try:
            length = int(self.headers.get('Content-Length', '0'))
        except ValueError:
            return None
        if not 0 < length <= limit:
            return None
        return self.rfile.read(length)

    def do_POST(self):
        path = urlsplit(self.path).path
        ip = self.headers.get('X-Real-IP') or self.client_address[0]
        if path == '/api/chat/verify':
            self.body(MAX_BODY)
            lang, stage = verify(self.params().get('t', ''), True)
            nonce = secrets.token_urlsafe(12)
            return self.page(200 if stage != 'bad' else 404, unsub_page(lang, stage, VERIFY_PAGE, nonce), nonce)
        if path == '/api/chat/unsubscribe':
            self.body(MAX_BODY)   # Gmail's one-click sends "List-Unsubscribe=One-Click"
            lang, stage = unsubscribe(self.params().get('t', ''), True)
            return self.page(200 if stage != 'bad' else 404, unsub_page(lang, stage))
        if path == '/api/chat/upload':
            params = self.params()
            visitor = params.get('v', '')
            if not VISITOR_RE.match(visitor):
                return self.reply(400, {'error': 'visitor'})
            data = self.body(MAX_FILE)
            if data is None:
                return self.reply(413, {'error': 'size'})
            if not allowed(ip, len(data)):
                return self.reply(429, {'error': 'limit'})
            if files_total() + len(data) > FILES_TOTAL:
                log('files: storage is full')
                return self.reply(507, {'error': 'full'})
            fid = store_file(visitor, params.get('name'), data)
            if not fid:
                log('files: storage is full')
                return self.reply(507, {'error': 'full'})
            mid, now = add_message(visitor, '', clean(params.get('page'), MAX_PAGE).replace('\n', ' '),
                                   clean(params.get('contact'), MAX_CONTACT).replace('\n', ' '),
                                   'ru' if params.get('lang') == 'ru' else 'en', fid, country(ip))
            row = q('SELECT name, size, image FROM files WHERE id = ?', fid)[0]
            letter_later(visitor, ip)
            return self.reply(200, {'id': mid, 't': now, 'file': file_view(fid, *row)})
        if path == '/api/chat/subscribe':
            visitor = self.params().get('v', '')
            raw = self.body(MAX_BODY)
            try:
                data = json.loads(raw) if raw else None
            except ValueError:
                data = None
            if not VISITOR_RE.match(visitor) or not allowed(ip):
                return self.reply(400, {'error': 'visitor'})
            return self.reply(200 if subscribe(visitor, data) else 400, {})
        if path == '/api/chat/contact':
            visitor = self.params().get('v', '')
            raw = self.body(MAX_BODY)
            try:
                data = json.loads(raw) if raw else None
            except ValueError:
                data = None
            if not VISITOR_RE.match(visitor) or not isinstance(data, dict):
                return self.reply(400, {'error': 'body'})
            if not allowed(ip):
                return self.reply(429, {'error': 'limit'})
            if not set_contact(visitor, clean(data.get('contact'), MAX_CONTACT).replace('\n', ' '),
                               'ru' if data.get('lang') == 'ru' else 'en'):
                return self.reply(404, {})
            letter_later(visitor, ip)
            return self.reply(200, {})
        if path != '/api/chat/send':
            return self.reply(404, {'error': 'not found'})
        raw = self.body(MAX_BODY)
        try:
            data = json.loads(raw) if raw else None
        except ValueError:
            data = None
        if not isinstance(data, dict):
            return self.reply(400, {'error': 'body'})
        visitor = str(data.get('v', ''))
        text = clean(data.get('text'), MAX_TEXT)
        if not VISITOR_RE.match(visitor) or not text:
            return self.reply(400, {'error': 'message'})
        if data.get('website'):   # the hidden field only robots fill in: pretend it worked
            return self.reply(200, {'id': 0, 't': int(time.time())})
        if not allowed(ip):
            return self.reply(429, {'error': 'limit'})
        mid, now = add_message(visitor, text, clean(data.get('page'), MAX_PAGE).replace('\n', ' '),
                               clean(data.get('contact'), MAX_CONTACT).replace('\n', ' '),
                               'ru' if data.get('lang') == 'ru' else 'en', cc=country(ip))
        letter_later(visitor, ip)
        self.reply(200, {'id': mid, 't': now})


# -- Watchdog: a stuck part restarts the whole service, and the owner hears of it -------
#
# Each loop marks the time of its turn. If one is silent too long, or the web part stops answering, the process ends
# and systemd starts it again (Restart=always), so nothing stays broken unseen as on 2026-12-16. While all is well
# the watchdog tells systemd so (WatchdogSec in the unit): a process frozen as a whole is killed and restarted too.

LIMITS = {'updates': 600,     # a long poll is 50 s; one answer with a 20 MB file may take ~3 min
          'sender': 900,      # 30 s nap; one message: a photo upload, then as a file, 180 s each
          'mailbox': 900}     # a minute's nap, IMAP steps of up to 60 s; one letter may go on to Telegram
beats = {}
current = {}       # loop name -> 'kind:key' of the item it works on
BLAMED = os.path.join(os.path.dirname(DB_PATH), 'hung-items.json')   # item -> how often the service hung on it
busy = {}          # thread name -> start of its current Telegram call. Timeouts there are per socket step, not for a
NET_GRACE = 1800   # whole transfer: a slow 20 MB file is work, not a hang (up to half an hour)
RESTART_NOTE = os.path.join(os.path.dirname(DB_PATH), 'restart-reason')
RESTART_TOLD = os.path.join(os.path.dirname(DB_PATH), 'restart-told')


def beat(name):
    beats[name] = time.time()


def working(name, kind=None, key=None):
    """What a loop is busy with now (or nothing): if the watchdog finds that loop stuck, this item is to blame."""
    if kind:
        current[name] = f'{kind}:{key}'
    else:
        current.pop(name, None)


def blamed():
    try:
        with open(BLAMED, encoding='utf-8') as source:
            return json.load(source)
    except (OSError, ValueError):
        return {}


def hung(kind, key):
    """True when the service hung twice on this very item: then it is skipped, so it cannot keep the chat
    restarting for ever. Only a hang of the loop working on it counts: not other restarts, not a deploy."""
    return blamed().get(f'{kind}:{key}', 0) >= 2


def sd_notify(message):
    address = os.environ.get('NOTIFY_SOCKET')
    if not address:
        return
    if address.startswith('@'):
        address = '\0' + address[1:]
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sock:
            sock.connect(address)
            sock.sendall(message.encode())
    except OSError as error:
        log('sd_notify:', error)


def restart(reason, stuck=()):
    """Ends the process at once (other threads may hold locks: no database here); systemd starts it again in 5 s.
    The items the stuck loops were working on are noted, so a twice-hung item is skipped next time."""
    log('watchdog: restarting,', reason)
    try:
        counts = blamed()
        for name in stuck:
            if name in current:
                counts[current[name]] = counts.get(current[name], 0) + 1
        with open(BLAMED, 'w', encoding='utf-8') as note:
            json.dump(dict(list(counts.items())[-50:]), note)
        with open(RESTART_NOTE, 'w', encoding='utf-8') as note:
            note.write(reason)
    except Exception:
        pass
    os._exit(1)


def web_answers():
    connection = http.client.HTTPConnection('127.0.0.1', PORT, timeout=10)
    try:
        connection.request('GET', '/api/chat/push-key')
        return connection.getresponse().status == 200
    finally:
        connection.close()


def watchdog():
    started = time.time()
    misses = 0
    while True:
        time.sleep(30)
        try:
            now = time.time()
            stuck = [name for name, limit in LIMITS.items()
                     if now - beats.get(name, started) > limit and not now - busy.get(name, 0) < NET_GRACE]
            try:
                q('SELECT 1')
                healthy = web_answers()
            except Exception as error:
                log('watchdog:', type(error).__name__, error)
                healthy = False
            misses = 0 if healthy else misses + 1
            if misses >= 3:   # a minute and a half of no answers, not one slow moment
                stuck.append('веб-часть (сайт не получает ответов)')
            if stuck:
                restart('завис ' + ', '.join(stuck), stuck)
            sd_notify('WATCHDOG=1')
        except Exception as error:   # the watchdog itself must not die either
            log('watchdog:', type(error).__name__, error)


def thread_died(args):
    """A long-lived thread must never end: if one does anyway, restart everything."""
    log('thread died:', args.thread.name if args.thread else '?', args.exc_type.__name__, no_token(args.exc_value))
    if args.thread and args.thread.name in LIMITS:
        restart(f'упал поток {args.thread.name}: {args.exc_type.__name__}', [args.thread.name])


def tell_restart():
    """After a restart by the watchdog: one line to the owner (at most once an hour, if it keeps happening)."""
    try:
        with open(RESTART_NOTE, encoding='utf-8') as note:
            reason = note.read().strip()
    except OSError:
        return
    try:
        told = os.path.getmtime(RESTART_TOLD)
    except OSError:
        told = 0
    if time.time() - told < 3600:
        log('restart not told (told within the hour):', reason)
        os.remove(RESTART_NOTE)
        return
    for _ in range(30):   # Telegram may be the reason: keep trying for a while
        try:
            say(f'⚠️ Чат на сайте перезапустился сам: {reason}.\n'
                'Ответы, отправленные в это время, бот заберёт сам (Telegram хранит их сутки).')
            break
        except RuntimeError as error:
            log('restart note:', error)
            time.sleep(60)
    else:
        return
    try:
        os.remove(RESTART_NOTE)
        with open(RESTART_TOLD, 'w'):
            pass
        os.utime(RESTART_TOLD)
    except OSError:
        pass


if __name__ == '__main__':
    threading.excepthook = thread_died
    geo_open()
    for target in (updates, sender, mailbox):
        threading.Thread(target=target, name=target.__name__, daemon=True).start()
    threading.Thread(target=watchdog, name='watchdog', daemon=True).start()
    threading.Thread(target=tell_restart, name='tell_restart', daemon=True).start()
    log(f'somov-chat on 127.0.0.1:{PORT}')
    ThreadingHTTPServer(('127.0.0.1', PORT), Handler).serve_forever()
