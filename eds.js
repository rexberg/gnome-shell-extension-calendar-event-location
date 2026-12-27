// SPDX-License-Identifier: GPL-2.0-or-later

// Looks up an event's LOCATION from Evolution Data Server over D-Bus.
// gnome-shell-calendar-server event ids are "<source_uid>\n<uid>\n<rid>".
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

// The factory's bus name carries an API version (Calendar8 in EDS 3.5x).
const FACTORY_BUS_RE = /^org\.gnome\.evolution\.dataserver\.Calendar(\d+)$/;
const FALLBACK_FACTORY_BUS = 'org.gnome.evolution.dataserver.Calendar8';
const FACTORY_PATH = '/org/gnome/evolution/dataserver/CalendarFactory';
const FACTORY_IFACE = 'org.gnome.evolution.dataserver.CalendarFactory';
const CAL_IFACE = 'org.gnome.evolution.dataserver.Calendar';

function dbusCall(bus, path, iface, method, params, cancellable) {
    return new Promise((resolve, reject) => {
        Gio.DBus.session.call(bus, path, iface, method, params, null,
            Gio.DBusCallFlags.NONE, 5000, cancellable, (conn, res) => {
                try {
                    resolve(conn.call_finish(res).deepUnpack());
                } catch (e) {
                    reject(e);
                }
            });
    });
}

function unescapeText(s) {
    return s.replace(/\\([\\;,nN])/g, (m, c) => (c === 'n' || c === 'N' ? '\n' : c));
}

// Returns the LOCATION of the VEVENT matching rid (or the master), or ''.
export function parseLocation(ics, rid) {
    const lines = ics.replace(/\r\n[ \t]/g, '').replace(/\n[ \t]/g, '').split(/\r?\n/);
    const events = [];
    let cur = null;
    for (const line of lines) {
        if (line === 'BEGIN:VEVENT') {
            cur = {rid: null, location: ''};
        } else if (line === 'END:VEVENT') {
            if (cur)
                events.push(cur);
            cur = null;
        } else if (cur) {
            const m = line.match(/^([A-Za-z-]+)((?:;[^:]*)?):(.*)$/);
            if (!m)
                continue;
            const name = m[1].toUpperCase();
            if (name === 'LOCATION')
                cur.location = unescapeText(m[3]).trim();
            else if (name === 'RECURRENCE-ID')
                cur.rid = m[3];
        }
    }
    const norm = s => (s || '').replace(/[^0-9T]/g, '');
    const r = norm(rid);
    const pick = (r && events.find(e => e.rid && (norm(e.rid).startsWith(r) || r.startsWith(norm(e.rid))))) ||
        events.find(e => !e.rid) || events[0];
    return pick ? pick.location : '';
}

export class LocationLookup {
    constructor() {
        this._calendars = new Map(); // source uid -> Promise<[path, bus]>
        this._cache = new Map(); // event id -> Promise<string>
        this._cancellable = new Gio.Cancellable();
    }

    clear() {
        this._cache.clear();
    }

    destroy() {
        this._cancellable.cancel();
        this._cache.clear();
        this._calendars.clear();
    }

    _findFactory() {
        if (!this._factory) {
            const pick = names => names
                .map(n => [n, FACTORY_BUS_RE.exec(n)?.[1]])
                .filter(([, v]) => v !== undefined)
                .sort((a, b) => b[1] - a[1])[0]?.[0];
            const list = method => dbusCall('org.freedesktop.DBus', '/org/freedesktop/DBus',
                'org.freedesktop.DBus', method, null, this._cancellable).then(([names]) => names);
            this._factory = list('ListNames')
                .then(names => pick(names) ?? list('ListActivatableNames').then(pick))
                .then(name => name ?? FALLBACK_FACTORY_BUS)
                .catch(() => FALLBACK_FACTORY_BUS);
        }
        return this._factory;
    }

    _openCalendar(sourceUid) {
        let p = this._calendars.get(sourceUid);
        if (!p) {
            p = this._findFactory().then(bus => dbusCall(bus, FACTORY_PATH, FACTORY_IFACE, 'OpenCalendar',
                new GLib.Variant('(s)', [sourceUid]), this._cancellable));
            p.catch(() => this._calendars.delete(sourceUid));
            this._calendars.set(sourceUid, p);
        }
        return p;
    }

    async _getObject(sourceUid, uid, rid) {
        const [path, bus] = await this._openCalendar(sourceUid);
        try {
            const [ics] = await dbusCall(bus, path, CAL_IFACE, 'GetObject',
                new GLib.Variant('(ss)', [uid, rid]), this._cancellable);
            return ics;
        } catch (e) {
            if (rid) // occurrence of a recurring event without its own object
                return this._getObject(sourceUid, uid, '');
            this._calendars.delete(sourceUid); // the calendar may have gone away
            throw e;
        }
    }

    getLocation(eventId) {
        let p = this._cache.get(eventId);
        if (!p) {
            const [sourceUid, uid, rid = ''] = eventId.split('\n');
            p = (sourceUid && uid
                ? this._getObject(sourceUid, uid, rid).then(ics => parseLocation(ics, rid))
                : Promise.resolve('')
            ).catch(e => {
                if (!e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                    console.warn(`calendar-event-location: ${eventId.replace(/\n/g, ' | ')}: ${e.message}`);
                this._cache.delete(eventId);
                return '';
            });
            this._cache.set(eventId, p);
        }
        return p;
    }
}
