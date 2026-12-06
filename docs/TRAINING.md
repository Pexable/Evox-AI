# Training EVOX (lessons)

Gemini/Claude cannot be re-trained from the app, so EVOX "learns" by **lessons**:
short rules saved in Memory and added to every future prompt.

1. Under each EVOX answer there are 👍 / 👎.
2. 👍 only saves the rating.
3. 👎 opens a box: "What should the answer have been?" (optional). If you write something,
   it becomes a **lesson** (Memory page, label "শেখানো"). You can edit or delete it there.
4. Before each answer EVOX picks up to 15 lessons that best match your question and follows them.

Safety: lessons respect the "learning" switch, are skipped if they look like secrets/passwords,
and are never saved without you writing them.

API: `POST /api/v1/feedback/messages/{id}` `{rating: 1|-1, correction?}`,
`GET /api/v1/feedback/conversations/{id}`.
