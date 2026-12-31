#if os(iOS)
import Foundation

/// The app's own eyes and fingers on a page. It runs in a world of its own: it sees the same page
/// the person does, and the page's scripts can neither see it nor change what it says.
enum BrowserScript {
    static let source = #"""
    (() => {
      if (globalThis.jot) return;
      const seen = new Map(), known = new WeakMap(), secrets = new WeakSet(), once = new WeakSet();
      // Cut between letters and never inside one: half an emoji would spoil the whole answer.
      const whole = (text) => (text && text.toWellFormed ? text.toWellFormed() : text || '');
      const cut = (text, length) => (text.length > length ? text.slice(0, length).replace(/[\uD800-\uDBFF]$/, '') : text);
      const clip = (text, length = 140) => { const one = whole(text).replace(/\s+/g, ' ').trim(); return one.length > length ? cut(one, length - 1) + '…' : one; };
      const host = () => location.hostname.toLowerCase().replace(/^www\./, '');
      const box = (el) => el.getBoundingClientRect();
      // What isn't seen isn't told: a page can hide words for an AI that a person never reads.
      const visible = (el) => {
        if (el.checkVisibility && !el.checkVisibility({ opacityProperty: true, visibilityProperty: true, contentVisibilityAuto: true })) return false;
        const r = box(el);
        if (r.width < 2 || r.height < 2) return getComputedStyle(el).display === 'contents' || (el.children.length > 0 && getComputedStyle(el).overflow === 'visible');
        return r.right > 0 && r.left < Math.max(innerWidth, document.documentElement.scrollWidth) && r.bottom + scrollY > 0;
      };
      const legible = (el) => { const s = getComputedStyle(el); return parseFloat(s.fontSize) >= 6 && s.color !== 'rgba(0, 0, 0, 0)' && s.color !== s.backgroundColor; };
      const byIds = (ids) => (ids || '').split(/\s+/).map((id) => document.getElementById(id)?.innerText || '').join(' ');
      // A label's own words, without those of what it holds (every option of a list, say).
      const labelText = (label) => {
        const words = document.createTreeWalker(label, NodeFilter.SHOW_TEXT);
        let text = '';
        for (let node; (node = words.nextNode());) if (!node.parentElement.closest('select, textarea, button, script, style')) text += node.data + ' ';
        return text;
      };
      const name = (el) => {
        const label = el.getAttribute('aria-label') || byIds(el.getAttribute('aria-labelledby'));
        if (label.trim()) return clip(label);
        if (el.labels && el.labels.length) { const text = [...el.labels].map(labelText).join(' '); if (text.trim()) return clip(text); }
        if (el.tagName === 'INPUT' && ['submit', 'button', 'reset'].includes(el.type)) return clip(el.value || el.type);
        if (['INPUT', 'TEXTAREA', 'SELECT'].includes(el.tagName) || el.isContentEditable) return clip(el.placeholder || el.title || el.getAttribute('data-placeholder') || el.name || '');
        const said = clip(el.innerText);
        if (said) return said;
        const picture = el.querySelector('img[alt], svg[aria-label], svg title');
        return clip(el.title || picture?.alt || picture?.getAttribute?.('aria-label') || picture?.textContent || '');
      };
      const role = (el) => {
        const tag = el.tagName, said = (el.getAttribute('role') || '').toLowerCase();
        // A box drawn by the page over its own, hidden: what's seen and pressed is its label.
        if (tag === 'LABEL') return ['checkbox', 'radio'].includes(el.control?.type) && !visible(el.control) ? 'check' : null;
        if (tag === 'SELECT') return 'choice';
        if (tag === 'TEXTAREA') return 'field';
        if (tag === 'INPUT') {
          if (['checkbox', 'radio'].includes(el.type)) return 'check';
          if (['submit', 'button', 'reset', 'image'].includes(el.type)) return 'button';
          return ['hidden', 'file', 'range', 'color'].includes(el.type) ? null : 'field';
        }
        if (el.isContentEditable && !el.parentElement?.isContentEditable) return 'field';
        if (['checkbox', 'radio', 'switch', 'menuitemcheckbox', 'menuitemradio'].includes(said)) return 'check';
        // One that goes nowhere, or that says it's a button, does something.
        if (tag === 'A' && el.hasAttribute('href')) {
          const to = el.getAttribute('href').trim();
          if (said === 'button' || el.hasAttribute('onclick') || to === '' || to === '#' || /^javascript:/i.test(to)) return 'button';
          return 'link';
        }
        if (tag === 'BUTTON' || tag === 'SUMMARY' || ['button', 'tab', 'menuitem', 'option', 'link'].includes(said)) return 'button';
        if (el.hasAttribute('onclick') && el.innerText && el.innerText.length < 120) return 'button';
        return null;
      };
      const writes = (el) => el.tagName === 'TEXTAREA' || (el.tagName === 'INPUT' && !['hidden', 'submit', 'button', 'reset', 'image', 'checkbox', 'radio', 'file'].includes(el.type));
      const formOf = (el) => {
        const form = el.form || el.closest?.('form, [role=form], [role=search]');
        if (!form) return null;
        const fields = [...form.querySelectorAll('input, textarea')].filter((f) => writes(f) && visible(f));
        const one = fields.length === 1 && fields[0].tagName === 'INPUT';
        // Flights, rooms, filters: several fields to look for something, as its button says.
        const goes = [...form.querySelectorAll('button, input[type=submit]')].filter((b) => b.type === 'submit' && visible(b)).map((b) => (b.innerText || b.value || b.getAttribute('aria-label') || '').trim());
        const finds = goes.length === 1 && /^(buscar|search|find|filtrar|filter|ver resultados|mostrar|show|consultar)/i.test(goes[0]) && !form.querySelector('input[type=password], textarea');
        return {
          hasPassword: !!form.querySelector('input[type=password]'),
          hasCard: !!form.querySelector('[autocomplete*="cc-"], [name*="card" i][name*="num" i], iframe[src*="stripe"], iframe[name*="card" i]'),
          fields: fields.length,
          isSearch: form.getAttribute('role') === 'search' || finds || (one && (fields[0].type === 'search' || /^(q|s|query|search|buscar?|k|keyword)$/i.test(fields[0].name || '')))
        };
      };
      // One that has ever been a password's stays so, though the page shows it now in letters.
      const isSecret = (el) => { if (el.type === 'password') once.add(el); return secrets.has(el) || once.has(el); };
      // A card's or a code's, whatever it's called and though the page doesn't say so.
      const luhn = (text) => { const d = text.replace(/[\s-]/g, ''); if (!/^\d{13,19}$/.test(d)) return false; let sum = 0; [...d].reverse().forEach((c, i) => { let n = +c; if (i % 2) { n *= 2; if (n > 9) n -= 9; } sum += n; }); return sum % 10 === 0; };
      const purposeOf = (el) => {
        const own = (el.getAttribute('autocomplete') || '').toLowerCase();
        if (!['INPUT', 'SELECT'].includes(el.tagName) || own.includes('cc-') || own.includes('one-time') || own.includes('password')) return own;
        const said = [el.name, el.id, el.placeholder, name(el)].join(' ').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
        if (luhn(el.value || '') || /card.?(num|no\b|holder)|\b(cc|card|carte|cartao|tarjeta).{0,14}(num|cred|deb)|(num|nº|no\.?).{0,14}(card|carte|cartao|tarjeta)|credit.?card|tarjeta|\bcvv|\bcvc|\bcsc\b|\biban\b/.test(said)) return 'cc-number';
        if (!/postal|zip|promo|descuento|discount|coupon|cupon|pais|country|area|referr|regalo|gift/.test(said) && /\botp\b|\b2fa\b|one.?time|verif|\bcodigo\b|\bcode\b|passcode|\btoken\b|\bpin\b/.test(said)) return 'one-time-code';
        return own;
      };
      // What the person writes on the page is theirs: only what was there or was written for them is told.
      const mine = new WeakMap();
      const valueOf = (el) => {
        const now = el.isContentEditable ? el.innerText : el.value;
        if (!now || !now.trim()) return '';
        return mine.get(el) === now || (!el.isContentEditable && now === el.defaultValue) ? clip(now, 200) : '(filled in)';
      };
      // The row a button is in, to tell one "Delete" from the next.
      const near = (el) => {
        const own = el.textContent.trim().length;
        for (let up = el.parentElement, n = 0; up && up !== document.body && n < 6; up = up.parentElement, n++) { const text = up.textContent.replace(/\s+/g, ' ').trim(); if (text.length > own + 6) return text.length < 1200 ? clip(up.innerText, 90) : null; }
        return null;
      };
      const describe = (el) => {
        const kind = role(el), type = isSecret(el) ? 'password' : (el.type || '').toLowerCase();
        let ref = known.get(el);
        if (!ref) { ref = ++jot.next; known.set(el, ref); seen.set(ref, new WeakRef(el)); }
        const said = name(el), secret = isSecret(el);
        return {
          ref, role: kind, name: said, type: kind === 'field' ? type : '', purpose: ['field', 'choice'].includes(kind) ? purposeOf(el) : '',
          link: kind === 'link' ? el.href : '',
          sends: (el.tagName === 'BUTTON' && el.type === 'submit' && !!el.form) || (el.tagName === 'INPUT' && ['submit', 'image'].includes(el.type)),
          form: ['button', 'field'].includes(kind) ? formOf(el) : null,
          value: kind === 'choice' ? clip(el.selectedOptions?.[0]?.text) : kind === 'field' && !secret ? valueOf(el) : '',
          near: kind === 'button' ? near(el) : null,
          options: kind === 'choice' ? [...el.options].slice(0, 60).map((o) => clip(o.text, 60)) : [],
          picture: ['link', 'button'].includes(kind) ? picture(el) : null,
          isOn: (el.tagName === 'LABEL' ? el.control : el).checked === true || el.getAttribute('aria-checked') === 'true'
        };
      };
      // A picture worth showing, by a number: its address stays with the app.
      const drawn = new WeakMap();
      const picture = (el) => {
        const img = el.tagName === 'IMG' ? el : el.querySelector('img');
        if (!img || box(img).width < 60 || box(img).height < 40) return null;
        const src = img.currentSrc || img.src || '';
        if (!src.startsWith('https://') && !src.startsWith('jotfolk-sample://')) return null;
        let n = drawn.get(img);
        if (!n) { n = ++jot.nextPicture; drawn.set(img, n); }
        jot.pictures[n] = src;
        return n;
      };
      const find = (ref) => { const el = seen.get(ref)?.deref(); return el && el.isConnected ? el : null; };
      const skipped = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'HEAD', 'META', 'LINK', 'CANVAS', 'VIDEO', 'AUDIO', 'OBJECT']);
      const block = new Set(['block', 'flex', 'grid', 'list-item', 'table', 'table-row', 'table-cell', 'flow-root']);
      const read = (root, skip) => {
        const items = [];
        let words = '', held = [];
        const flush = () => { const text = clip(words, 900); words = ''; if (text.length > 1) items.push({ text }); items.push(...held); held = []; };
        // A link in the middle of a sentence is told in it, with its number behind, and not on a line of its own.
        const isWithin = (el) => getComputedStyle(el).display === 'inline' && (el.parentElement?.textContent.trim().length || 0) - el.textContent.trim().length > 20 && !['flex', 'grid', 'inline-flex'].includes(getComputedStyle(el.parentElement).display);
        const within = (el) => { const element = describe(el); held.push({ element: { ...element, inline: true } }); return `${element.name} [${element.ref}]`; };
        const walk = (node) => {
          if (items.length > 900) return;
          if (node.nodeType === 3) { if (node.data.trim() && node.parentElement && legible(node.parentElement)) words += node.data; else if (words) words += ' '; return; }
          if (node.nodeType !== 1 || node === skip || skipped.has(node.tagName) || node.getAttribute('aria-hidden') === 'true') return;
          if (node.tagName === 'IFRAME') { if (visible(node) && box(node).height > 40) { flush(); let from = ''; try { from = new URL(node.src).hostname; } catch {} items.push({ text: `(a frame from ${from || 'another place'}: what's in it can't be read)` }); } return; }
          if (!visible(node)) return;
          const kind = role(node);
          // The number of a footnote says nothing here.
          if (kind === 'link' && /^\[?[\d\w]{1,3}\]?$/.test(name(node)) && node.hash && node.pathname === location.pathname) { words += ' '; return; }
          if (kind === 'link' && isWithin(node) && name(node)) { words += ' ' + within(node) + ' '; return; }
          if (kind) { flush(); items.push({ element: describe(node) }); if (node.tagName === 'LABEL') node.querySelectorAll('a[href]').forEach((el) => { if (visible(el)) items.push({ element: describe(el) }); }); return; }
          // The words of a label are said as the name of what it's for.
          if (node.tagName === 'LABEL' && node.control && role(node.control) && visible(node.control)) { flush(); node.querySelectorAll('a[href], input, select, textarea').forEach((el) => { if (visible(el) && role(el)) items.push({ element: describe(el) }); }); return; }
          if (/^H[1-6]$/.test(node.tagName)) { flush(); const text = clip(node.innerText, 200), only = node.querySelectorAll('a[href]');
            if (text && only.length === 1 && visible(only[0]) && clip(only[0].innerText, 200) === text) { items.push({ heading: within(only[0]) }); flush(); return; }
            if (text) items.push({ heading: text }); node.querySelectorAll('a[href], button').forEach((el) => { if (visible(el) && role(el)) items.push({ element: describe(el) }); }); return; }
          if (node.tagName === 'IMG') { const n = picture(node); if (n) words += ` (picture ${n}${node.alt ? ': ' + clip(node.alt, 80) : ''}) `; return; }
          if (node.tagName === 'BR') { flush(); return; }
          const isBlock = block.has(getComputedStyle(node).display);
          if (isBlock) flush();
          (node.shadowRoot || node).childNodes.forEach(walk);
          if (isBlock) flush();
        };
        walk(root); flush();
        return items;
      };
      const cover = () => {
        const over = [...document.querySelectorAll('dialog[open], [aria-modal="true"], [role=dialog], [role=alertdialog]')].filter(visible);
        return over.length ? over[over.length - 1] : null;
      };
      const setValue = (el, text) => {
        el.focus();
        if (el.isContentEditable) { document.getSelection().selectAllChildren(el); document.execCommand('insertText', false, text); return; }
        const kind = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement : HTMLInputElement;
        Object.getOwnPropertyDescriptor(kind.prototype, 'value').set.call(el, text);
        el.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, inputType: 'insertText', data: text }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
      };
      const push = (el) => {
        el.scrollIntoView({ block: 'center', inline: 'nearest' });
        // It opens here, where it's seen, and not in another window.
        if (el.tagName === 'A' && el.target && el.target !== '_self') el.target = '_self';
        const r = box(el), at = { bubbles: true, cancelable: true, composed: true, clientX: r.left + r.width / 2, clientY: r.top + r.height / 2, view: window };
        for (const kind of ['pointerdown', 'mousedown', 'pointerup', 'mouseup']) el.dispatchEvent(kind.startsWith('pointer') ? new PointerEvent(kind, { ...at, pointerType: 'touch', isPrimary: true }) : new MouseEvent(kind, at));
        el.focus?.();
        el.click();
      };
      const enter = (el) => {
        const key = { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true, cancelable: true, composed: true };
        const goes = el.dispatchEvent(new KeyboardEvent('keydown', key));
        el.dispatchEvent(new KeyboardEvent('keypress', key));
        el.dispatchEvent(new KeyboardEvent('keyup', key));
        if (goes && el.form && el.tagName !== 'TEXTAREA') el.form.requestSubmit();
      };
      const passwordField = () => [...document.querySelectorAll('input[type=password]')].filter((f) => visible(f) && !f.disabled && !f.readOnly && box(f).width > 20 && box(f).height > 8);
      const userField = (password) => {
        const scope = password?.form || document;
        const fields = [...scope.querySelectorAll('input')].filter((f) => ['text', 'email', 'tel', ''].includes(f.type) && visible(f) && !f.disabled && !f.readOnly);
        const named = fields.find((f) => /username|email/i.test(f.autocomplete) || /user|e-?mail|correo|usuario|login|identifier|account/i.test([f.name, f.id, f.placeholder, f.getAttribute('aria-label')].join(' ')));
        if (named) return named;
        return password ? fields.filter((f) => f.compareDocumentPosition(password) & Node.DOCUMENT_POSITION_FOLLOWING).pop() : null;
      };
      const sender = (el) => {
        const scope = el.form || document;
        const all = [...scope.querySelectorAll('button, input[type=submit], [role=button]')].filter(visible);
        return all.find((b) => b.type === 'submit' && b.form) || all.find((b) => /^(entrar|iniciar|acceder|continuar|siguiente|log ?in|sign ?in|next|continue)/i.test(name(b)));
      };
      // Whether what's written there would go to the site that's on screen.
      const staysHere = (el) => { if (!el.form) return true; try { const to = new URL(el.form.action || location.href, location.href); return to.protocol === location.protocol && to.hostname.toLowerCase().replace(/^www\./, '') === host(); } catch { return false; } };

      const jot = globalThis.jot = {
        next: 0,
        nextPicture: 0,
        pictures: {},
        read(start, startPicture) {
          jot.next = Math.max(jot.next, start);
          jot.nextPicture = Math.max(jot.nextPicture, startPicture || 0);
          jot.pictures = {};
          const over = cover(), items = over ? [...read(over), { text: '(Behind that:)' }] : [];
          items.push(...read(document.body || document.documentElement, over));
          return { url: location.href, title: clip(document.title, 200), items, isCovered: !!over, next: jot.next, pictures: Object.entries(jot.pictures).map(([n, url]) => ({ n: Number(n), url })), nextPicture: jot.nextPicture };
        },
        look(ref) {
          const el = find(ref);
          if (!el) return null;
          el.scrollIntoView({ block: 'center', inline: 'nearest' });
          const r = box(el);
          return { site: host(), element: describe(el), disabled: el.disabled === true || el.getAttribute('aria-disabled') === 'true', x: r.left + scrollX, y: r.top + scrollY, width: r.width, height: r.height };
        },
        // What the dialog over the page says, now, without its buttons.
        over() {
          const el = cover();
          if (!el) return '';
          const copy = el.cloneNode(true);
          copy.querySelectorAll('button, a, input, select, textarea, [role=button], script, style').forEach((b) => b.remove());
          return clip(copy.textContent, 600);
        },
        press(ref) { const el = find(ref); if (!el) return false; push(el); return true; },
        write(ref, text, sends) {
          const el = find(ref);
          if (!el || isSecret(el) || role(el) !== 'field') return false;
          setValue(el, text);
          mine.set(el, el.isContentEditable ? el.innerText : el.value);
          if (sends) enter(el);
          return true;
        },
        // A code the person wrote in the app, for this field of this very site.
        fill(site, ref, text) {
          const el = find(ref);
          if (!el || host() !== site || !staysHere(el)) return false;
          secrets.add(el);
          // Six boxes of one letter each: they go on by themselves.
          const boxes = el.maxLength === 1 && el.form ? [...el.form.querySelectorAll('input')].filter((f) => f.maxLength === 1 && visible(f)) : [];
          if (boxes.length > 1) [...text].slice(0, boxes.length).forEach((letter, i) => { secrets.add(boxes[i]); setValue(boxes[i], letter); }); else setValue(el, text);
          return true;
        },
        // The best picture the site has of itself.
        icon() {
          const all = [...document.querySelectorAll('link[rel~="apple-touch-icon"], link[rel="apple-touch-icon-precomposed"], link[rel~="icon"]')]
            .map((l) => ({ href: l.href, size: parseInt(l.sizes?.value) || (l.rel.includes('apple') ? 180 : 16) })).filter((l) => l.href.startsWith('https://') && !l.href.endsWith('.svg'));
          all.sort((a, b) => b.size - a.size);
          return all[0]?.href || (location.protocol === 'https:' ? location.origin + '/favicon.ico' : null);
        },
        // What there is to read, without the rest of the page.
        article() {
          const long = (el) => [...el.querySelectorAll('p')].filter(visible).reduce((sum, p) => sum + p.innerText.length, 0);
          let root = [...document.querySelectorAll('article, main, [role=main]')].filter(visible).sort((a, b) => long(b) - long(a))[0];
          if (!root || long(root) < 400) root = document.body;
          const blocks = [], told = new Set();
          for (const el of root.querySelectorAll('h1, h2, h3, h4, p, li, blockquote, pre, img, figcaption')) {
            if (blocks.length > 400) break;
            if (!visible(el) || el.closest('nav, footer, aside, header nav, [aria-hidden=true], form, button')) continue;
            if (el.tagName === 'IMG') { const src = el.currentSrc || el.src; if (box(el).width > 200 && src.startsWith('https://') && !told.has(src)) { told.add(src); blocks.push({ kind: 'image', text: clip(el.alt, 160), link: src }); } continue; }
            if (el.tagName !== 'LI' && el.closest('li, blockquote') && el.closest('li, blockquote') !== el) continue;
            const text = el.tagName === 'PRE' ? cut(whole(el.innerText), 4000) : clip(el.innerText.replace(/\[(\d{1,3}|editar|edit)\]/g, ''), 4000);
            if (text.length < 2 || told.has(text)) continue;
            told.add(text);
            blocks.push({ kind: { H1: 'heading1', H2: 'heading2', H3: 'heading3', H4: 'heading3', LI: 'bulleted', BLOCKQUOTE: 'quote', PRE: 'code' }[el.tagName] || 'paragraph', text, link: null });
          }
          const meta = (name) => document.querySelector(`meta[property="${name}"], meta[name="${name}"]`)?.content || '';
          // Its own title, without the name of the site that the tab puts after.
          const own = clip((root.querySelector('h1') || document.querySelector('h1'))?.innerText, 200), said = clip(meta('og:title') || document.title, 200);
          return { title: own && said.includes(own) ? own : said, site: meta('og:site_name'), author: clip(meta('author'), 80), image: meta('og:image'), blocks };
        },
        choose(ref, option) {
          const el = find(ref);
          if (!el) return false;
          if (el.tagName !== 'SELECT') { if (role(el) !== 'check') return false; push(el); return true; }
          const want = option.trim().toLowerCase();
          const found = [...el.options].find((o) => o.text.trim().toLowerCase() === want) || [...el.options].find((o) => o.text.toLowerCase().includes(want) || o.value.toLowerCase() === want);
          if (!found) return false;
          el.value = found.value;
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
          return true;
        },
        scroll(far) { const before = scrollY; scrollBy({ top: innerHeight * 0.85 * far, behavior: 'instant' }); return scrollY !== before; },
        door() {
          const password = passwordField(), user = userField(password[0]), last = password[0] || user, button = last ? sender(last) : null, said = button ? name(button) : '';
          return { site: host(), button: said, password: password.length, user: !!user, isNew: password.length > 1 || password.some((f) => /new-password/i.test(f.autocomplete)), staysHere: staysHere(password[0] || user || {}) };
        },
        // What the vault gives goes in only if the page is still the site it was for.
        enter(site, user, secret) {
          if (host() !== site || !['https:', 'jotfolk-sample:'].includes(location.protocol) || top !== self) return 'elsewhere';
          const passwords = passwordField(), password = passwords[0], who = userField(password);
          if (passwords.length > 1) return 'new';
          if (!password && !who) return 'none';
          if (!staysHere(password || who)) return 'elsewhere';
          if (who && who.value !== user) setValue(who, user);
          if (password) { secrets.add(password); setValue(password, secret); }
          const last = password || who, button = sender(last);
          setTimeout(() => { if (button) button.click(); else enter(last); }, 120);
          return password ? 'entered' : 'user';
        },
        rest(quiet, most) {
          return new Promise((done) => {
            let timer = setTimeout(end, quiet);
            const watch = new MutationObserver(() => { clearTimeout(timer); timer = setTimeout(end, quiet); });
            const last = setTimeout(end, most);
            function end() { watch.disconnect(); clearTimeout(timer); clearTimeout(last); done(true); }
            watch.observe(document.documentElement, { childList: true, subtree: true, attributes: true, characterData: true });
          });
        }
      };

      // The person signed in by hand: the app can offer to keep it. What the vault wrote isn't told again.
      let told = '';
      const tell = () => {
        if (top !== self) return;
        const password = passwordField().find((f) => f.value && !secrets.has(f));
        if (!password) {
          // The first of two steps: who, for when the password comes on the next page.
          const who = passwordField().length ? null : userField(null);
          if (who?.value) webkit.messageHandlers.jotDoor.postMessage({ site: host(), user: who.value, secret: '' });
          return;
        }
        const who = userField(password), key = (who?.value || '') + '\n' + password.value;
        if (key === told) return;
        told = key;
        webkit.messageHandlers.jotDoor.postMessage({ site: host(), user: who?.value || '', secret: password.value });
      };
      addEventListener('focusin', (e) => { if (e.target?.type === 'password') once.add(e.target); }, true);
      addEventListener('submit', tell, true);
      addEventListener('click', (e) => { if (e.isTrusted && e.target.closest?.('button, input[type=submit], [role=button]')) tell(); }, true);
      addEventListener('keydown', (e) => { if (e.isTrusted && e.key === 'Enter') tell(); }, true);
    })();
    """#
}
#endif
