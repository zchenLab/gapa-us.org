// Sends the membership application and mailing-list forms to the GAPA
// membership database (PostgreSQL on Supabase). See database/README.md.
//
// Fill these in from Supabase > Project Settings > API (or "API Keys"):
//   SUPABASE_URL: the Project URL, e.g. https://abcdefgh.supabase.co
//   SUPABASE_KEY: the anon / publishable key (it is meant to be public; it can
//                 only call the gapa_join, gapa_subscribe and gapa_tiers functions)
// Never put the service_role / secret key here.
const GAPA_DB = {
    SUPABASE_URL: 'https://cmxzqtrkqgkolzrebjmx.supabase.co',
    SUPABASE_KEY: 'sb_publishable_7cVBGlh-PEn07BreNhCXog_tdVFlWvC',
};

(function () {
    const configured = GAPA_DB.SUPABASE_URL && GAPA_DB.SUPABASE_KEY;

    function headers() {
        const h = { 'Content-Type': 'application/json', apikey: GAPA_DB.SUPABASE_KEY };
        // Legacy anon keys are JWTs and also go in Authorization; new
        // sb_publishable_ keys go only in the apikey header.
        if (GAPA_DB.SUPABASE_KEY.startsWith('eyJ')) h.Authorization = 'Bearer ' + GAPA_DB.SUPABASE_KEY;
        return h;
    }

    async function rpc(fn, body) {
        const res = await fetch(GAPA_DB.SUPABASE_URL.replace(/\/$/, '') + '/rest/v1/rpc/' + fn, {
            method: 'POST', headers: headers(), body: JSON.stringify(body),
        });
        if (!res.ok) throw new Error('HTTP ' + res.status);
        return res.json();
    }

    function show(form, ok, text) {
        const box = form.querySelector('.form-msg');
        box.className = box.className.replace(/\b(ok|err)\b/g, '').trim() + (ok ? ' ok' : ' err');
        box.textContent = text;
    }

    function collect(form) {
        const data = {};
        new FormData(form).forEach((v, k) => { data[k] = typeof v === 'string' ? v.trim() : v; });
        form.querySelectorAll('input[type=checkbox]').forEach(cb => { data[cb.name] = cb.checked; });
        return data;
    }

    function wire(form, fn) {
        if (!form) return;
        form.addEventListener('submit', async (e) => {
            e.preventDefault();
            if (!form.checkValidity()) {
                form.reportValidity();
                show(form, false, 'Please complete the required fields.');
                return;
            }
            if (!configured) {
                show(form, false, 'Online sign-up is not open yet. Please use the contact information below.');
                return;
            }
            const btn = form.querySelector('button[type=submit]');
            btn.disabled = true;
            try {
                const r = await rpc(fn, { p: collect(form) });
                show(form, r.ok, r.message);
                if (r.ok) form.reset();
            } catch (err) {
                show(form, false, 'Sorry, something went wrong. Please try again later.');
            } finally {
                btn.disabled = false;
            }
        });
    }

    // Keep the membership-type list in step with the database's dues table.
    async function loadTiers() {
        const sel = document.getElementById('jf-tier');
        if (!configured || !sel) return;
        try {
            const tiers = await rpc('gapa_tiers', {});
            if (!Array.isArray(tiers) || !tiers.length) return;
            sel.innerHTML = '';
            tiers.forEach(t => {
                const o = document.createElement('option');
                o.value = t.tier_code;
                o.textContent = t.name + ' ($' + Number(t.annual_dues).toFixed(0) + (t.tier_code === 'LIFETIME' ? ' once)' : '/year)');
                sel.appendChild(o);
            });
        } catch (err) { /* keep the built-in list */ }
    }

    window.addEventListener('DOMContentLoaded', () => {
        wire(document.getElementById('joinForm'), 'gapa_join');
        wire(document.getElementById('subscribeForm'), 'gapa_subscribe');
        loadTiers();
    });
})();
