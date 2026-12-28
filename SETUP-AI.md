# 🤖 Turn on the AI (one time, ~10 min)

The Claude key must stay secret, so it goes into Supabase — never into index.html.

## 1. Get a Claude API key
1. Go to **platform.claude.com** (the Claude Console — separate from claude.ai) and sign up / log in.
2. **Billing** → add a few dollars of credit (USD 5 lasts a long time with Haiku).
3. **Limits** → set a small monthly spend limit (e.g. USD 5) so a bill can never surprise you.
4. **API keys** → **Create key** → copy it (starts with `sk-ant-`). Don't paste it anywhere else!

## 2. Make the function in Supabase
1. Open your project at **supabase.com/dashboard** → left menu **Edge Functions**.
2. **Deploy a new function** → **Via Editor**.
3. Name it exactly: `office-ai`
4. Delete the sample code, paste ALL of `supabase/functions/office-ai/index.ts`, click **Deploy**.
5. Open the function → **Details / Settings** → turn **OFF** "Verify JWT" (Enforce JWT verification) → Save.
   (Your office uses the new `sb_publishable_` key, which isn't a JWT.)

## 3. Add the secret
1. **Edge Functions** → **Secrets** (or Project Settings → Edge Functions).
2. Add: Name `ANTHROPIC_API_KEY`, Value = your `sk-ant-...` key → **Save**.

## 4. Try it
Drag the `office-57-ai` folder to Netlify, open the office, and type in chat:

    @ai tell me a joke

In a meeting room: 🧾 Notes → **✨ AI summary**.

If something's wrong, the chat tells you what (no function / Verify JWT on / no key / no credits).
