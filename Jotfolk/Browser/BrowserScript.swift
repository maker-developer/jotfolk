#if os(iOS)
import Foundation

/// The app's own eyes and fingers on a page. It runs in a world of its own: it sees the same page
/// the person does, and the page's scripts can neither see it nor change what it says.
enum BrowserScript {
    static let source = #"""
    (() => {
      if (globalThis.jot) return;
      const seen = new Map(), known = new WeakMap(), secrets = new WeakSet(), once = new WeakSet();
      const clip = (text, length = 140) => { const one = (text || '').replace(/\s+/g, ' ').trim(); return one.length > length ? one.slice(0, length - 1) + '…' : one; };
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
        if (tag === 'A' && el.hasAttribute('href')) return 'link';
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
        return {
          hasPassword: !!form.querySelector('input[type=password]'),
          hasCard: !!form.querySelector('[autocomplete*="cc-"], [name*="card" i][name*="num" i], iframe[src*="stripe"], iframe[name*="card" i]'),
          fields: fields.length,
          isSearch: form.getAttribute('role') === 'search' || (one && (fields[0].type === 'search' || /^(q|s|query|search|buscar?|k|keyword)$/i.test(fields[0].name || '')))
        };
      };
      // One that has ever been a password's stays so, though the page shows it now in letters.
      const isSecret = (el) => { if (el.type === 'password') once.add(el); return secrets.has(el) || once.has(el); };
      const describe = (el) => {
        const kind = role(el), type = isSecret(el) ? 'password' : (el.type || '').toLowerCase();
        let ref = known.get(el);
        if (!ref) { ref = ++jot.next; known.set(el, ref); seen.set(ref, new WeakRef(el)); }
        const said = name(el), secret = isSecret(el);
        return {
          ref, role: kind, name: said, type: kind === 'field' ? type : '', purpose: (el.getAttribute('autocomplete') || '').toLowerCase(),
          link: kind === 'link' ? el.href : '',
          sends: (el.tagName === 'BUTTON' && el.type === 'submit' && !!el.form) || (el.tagName === 'INPUT' && ['submit', 'image'].includes(el.type)),
          form: ['button', 'field'].includes(kind) ? formOf(el) : null,
          value: kind === 'choice' ? clip(el.selectedOptions?.[0]?.text) : kind === 'field' && !secret ? clip(el.isContentEditable ? el.innerText : el.value, 200) : '',
          options: kind === 'choice' ? [...el.options].slice(0, 60).map((o) => clip(o.text, 60)) : [],
          isOn: (el.tagName === 'LABEL' ? el.control : el).checked === true || el.getAttribute('aria-checked') === 'true'
        };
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
          if (kind === 'link' && /^\[?[\d\w]{1,3}\]?$/.test(name(node)) && node.hash && node.pathname === location.pathname) return;
          if (kind === 'link' && isWithin(node) && name(node)) { words += ' ' + within(node) + ' '; return; }
          if (kind) { flush(); items.push({ element: describe(node) }); if (node.tagName === 'LABEL') node.querySelectorAll('a[href]').forEach((el) => { if (visible(el)) items.push({ element: describe(el) }); }); return; }
          // The words of a label are said as the name of what it's for.
          if (node.tagName === 'LABEL' && node.control && role(node.control) && visible(node.control)) { flush(); node.querySelectorAll('a[href], input, select, textarea').forEach((el) => { if (visible(el) && role(el)) items.push({ element: describe(el) }); }); return; }
          if (/^H[1-6]$/.test(node.tagName)) { flush(); const text = clip(node.innerText, 200), only = node.querySelectorAll('a[href]');
            if (text && only.length === 1 && visible(only[0]) && clip(only[0].innerText, 200) === text) { items.push({ heading: within(only[0]) }); flush(); return; }
            if (text) items.push({ heading: text }); node.querySelectorAll('a[href], button').forEach((el) => { if (visible(el) && role(el)) items.push({ element: describe(el) }); }); return; }
          if (node.tagName === 'IMG') { if (node.alt && box(node).width > 60) words += ` (picture: ${clip(node.alt, 100)}) `; return; }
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
        read(start) {
          jot.next = Math.max(jot.next, start);
          const over = cover(), items = over ? [...read(over), { text: '(Behind that:)' }] : [];
          items.push(...read(document.body || document.documentElement, over));
          return { url: location.href, title: clip(document.title, 200), items, isCovered: !!over, next: jot.next };
        },
        look(ref) {
          const el = find(ref);
          if (!el) return null;
          el.scrollIntoView({ block: 'center', inline: 'nearest' });
          const r = box(el);
          return { site: host(), element: describe(el), disabled: el.disabled === true || el.getAttribute('aria-disabled') === 'true', x: r.left + scrollX, y: r.top + scrollY, width: r.width, height: r.height };
        },
        press(ref) { const el = find(ref); if (!el) return false; push(el); return true; },
        write(ref, text, sends) {
          const el = find(ref);
          if (!el || isSecret(el)) return false;
          setValue(el, text);
          if (sends) enter(el);
          return true;
        },
        choose(ref, option) {
          const el = find(ref);
          if (!el) return false;
          if (el.tagName !== 'SELECT') { push(el); return true; }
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
          const password = passwordField(), user = userField(password[0]);
          return { site: host(), password: password.length, user: !!user, isNew: password.length > 1 || password.some((f) => /new-password/i.test(f.autocomplete)), staysHere: staysHere(password[0] || user || {}) };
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
