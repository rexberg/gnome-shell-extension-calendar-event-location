// SPDX-License-Identifier: GPL-2.0-or-later

import Clutter from 'gi://Clutter';
import Pango from 'gi://Pango';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {Extension, InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';

import {LocationLookup} from './eds.js';

export default class CalendarEventLocationExtension extends Extension {
    enable() {
        this._lookup = new LocationLookup();
        this._labels = new WeakMap(); // event box -> our location label
        this._generation = 0;
        this._injectionManager = new InjectionManager();
        this._item = Main.panel.statusArea.dateMenu._eventsItem;

        // setDate() calls this._reloadEvents() dynamically, so overriding it on
        // the instance catches day changes...
        const decorate = () => this._decorate();
        this._injectionManager.overrideMethod(this._item, '_reloadEvents',
            original => function (...args) {
                const ret = original.apply(this, args);
                decorate();
                return ret;
            });

        // ...but the event source's 'changed' handler was bound to the original
        // method, so redecorate after it runs (handlers run in connect order).
        this._source = this._item._eventSource;
        this._changedId = this._source?.connect('changed', () => {
            this._lookup.clear();
            this._decorate();
        }) ?? 0;

        this._decorate();
    }

    disable() {
        if (this._changedId)
            this._source.disconnect(this._changedId);
        this._changedId = 0;
        this._source = null;

        this._injectionManager.clear();
        this._injectionManager = null;

        for (const box of this._item._eventsList)
            this._labels.get(box)?.destroy();
        this._labels = null;
        this._item = null;

        this._lookup.destroy();
        this._lookup = null;
    }

    _decorate() {
        const item = this._item;
        const lookup = this._lookup;
        if (!item?._eventSource || !item._startDate || item._eventSource.isLoading)
            return;

        // Every rebuild of the event list is followed by a call to this
        // method, so a lookup started in the latest call still refers to boxes
        // that are alive and in the list.
        const generation = ++this._generation;

        const events = item._eventSource.getEvents(item._startDate, item._endDate);
        const boxes = [...item._eventsList].filter(c => c.has_style_class_name?.('event-box'));
        if (events.length !== boxes.length)
            return;

        events.forEach((event, i) => {
            const box = boxes[i];
            if (this._labels.has(box))
                return;

            lookup.getLocation(event.id).then(location => {
                // Skip if the extension was disabled or the list was
                // redecorated (and maybe rebuilt) meanwhile.
                if (!location || this._lookup !== lookup ||
                    generation !== this._generation || this._labels.has(box))
                    return;

                const label = new St.Label({
                    text: location.replace(/\s*\n\s*/g, ', '),
                    style_class: 'event-time event-location',
                    x_expand: true,
                    x_align: Clutter.ActorAlign.START,
                });
                label.clutter_text.set({
                    line_wrap: true,
                    line_wrap_mode: Pango.WrapMode.WORD_CHAR,
                    ellipsize: Pango.EllipsizeMode.NONE,
                });
                this._labels.set(box, label);
                box.add_child(label);
            });
        });
    }
}
