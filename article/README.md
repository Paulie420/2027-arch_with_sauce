# Publishing this article to techheart.life

`arch-usb-key.md` is the source. **It is not what you paste into the site.**

techheart.life stores `Article.content` as **raw HTML** and renders it with
`dangerouslySetInnerHTML` — there is no Markdown parsing at read time. Paste the
Markdown in and readers see literal `##`, `**bold**` and ``` fences.

## Convert first

```bash
node article/build-html.mjs
```

That writes `arch-usb-key.html` and prints the field values to use. It applies
the **same** `markdown-it` configuration the site itself uses in
`prisma/seed.ts` — `{ html: true, linkify: false, typographer: false }` plus the
custom `heading_open` rule that adds `id` and `class="scroll-mt-24"` — so the
output matches every other article on the site and the table of contents anchors
resolve. It also strips the `<h1>`, because the site renders `Article.title`
as the page heading and leaving it in shows the title twice.

Re-run it after **any** edit to the Markdown.

## Then publish

Go to `techheart.life/admin/articles/new` (admin login required) and fill in:

| Field | Value |
|---|---|
| Title | I Built an Arch Linux Installer Where the USB Stick IS the Key |
| Slug | `arch-linux-usb-stick-is-the-key` |
| Tags | `arch, linux, luks, encryption, btrfs, hyprland, kde` |
| Category | `linux` |
| Content | the contents of `arch-usb-key.html` |
| Excerpt | first paragraph, or write a one-liner |
| Published | tick when you are ready |

> ⚠️ **The content box is a Tiptap WYSIWYG, not a source view.** Pasting HTML
> into it means Tiptap parses it into its own schema, and anything the schema
> does not cover is silently dropped. This article is plain enough that it
> survives — headings, paragraphs, `<pre><code>`, links, `<hr>`, bold and italic
> are all supported — but **check the code blocks rendered as code** before you
> publish, since that is the part most likely to degrade.

### If Tiptap mangles it

POST the HTML straight to the API instead, which bypasses the editor entirely
and stores exactly what the converter produced. From a browser tab logged in as
admin (the session cookie is what authenticates):

```js
await fetch("/api/articles", {
  method: "POST",
  headers: { "Content-Type": "application/json" },
  body: JSON.stringify({
    title: "I Built an Arch Linux Installer Where the USB Stick IS the Key",
    slug: "arch-linux-usb-stick-is-the-key",
    content: "<paste the HTML here>",
    category: "linux",
    tags: ["arch", "linux", "luks", "encryption", "btrfs", "hyprland", "kde"],
    published: false,
  }),
}).then((r) => r.json());
```

Leave `published: false`, check it at `/articles/arch-linux-usb-stick-is-the-key`,
then flip it to published from the admin list once it looks right.

## Keep it in sync

The article references the install command, the repo URL and the guide link.
If any of those change in this project, edit the **Markdown**, re-run the
converter, and update the article on the site — the published copy lives in the
website's database and does not track this repo.
