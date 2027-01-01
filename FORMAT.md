# CareBoard document format, version 1

A `.careboard` file is UTF-8 JSON. The type identifier is `com.eimg.careboard.board`. Each file holds one board. The [starter files](Core/Boards) are working examples. No external assets or executable instructions are required.

```json
{
  "version": 1,
  "id": "05B32971-13B4-477F-B061-CAF3983DCE26",
  "name": "At home",
  "symbol": "house.fill",
  "pages": [{
    "id": "5976D3A6-B59B-43E8-947B-0174C1BA709C",
    "title": "Home",
    "prompt": "What would you like?",
    "picturesOnly": false,
    "choices": [{
      "id": "35EE18E4-842B-46CA-B041-F3509F388831",
      "label": "Pillow",
      "symbol": "bed.double.fill",
      "caption": "",
      "message": "Please adjust my pillow.",
      "action": "message"
    }]
  }]
}
```

All fields shown are required. IDs are UUID strings. Page IDs must be unique within the board and choice IDs unique across all its pages. Import and duplication assign a new board ID and preserve internal references. The first page opens first. Array order determines tile order. Each page needs a name and at least one labeled choice. Prompt, caption and message may be empty strings.

| Action | Destination | Effect |
| --- | --- | --- |
| `message` | Omit | Display and optionally speak the message, falling back to the label |
| `link` | Page UUID | Navigate without producing a message |
| `messageAndLink` | Page UUID | Communicate and navigate on the same committed selection |

The optional `destination` field refers to a page in this file. All pages must be reachable. A link to an ancestor returns to it without growing the back stack. With confirmation on, a pending message cannot advance the page until confirmed.

Use SF Symbol names in `symbol`. Optional `photo` and `recording` contain base64 data. The editor writes JPEG thumbnails up to 768 pixels and AAC audio in M4A up to 30 seconds. A photo overrides the symbol. A recording overrides generated speech, including the preview. Files include no calibration, settings, voice packs or history.

## Optional appearance fields

| Object | Field | Meaning when omitted |
| --- | --- | --- |
| Board | `coverColor` | White |
| Board | `coverSubtitle` | No description. Up to 120 characters when supplied. |
| Board | `showCoverArt` | Show the board symbol, as in earlier files. New boards set this to false. |
| Page | `textOnly` | Show artwork with the label unless `picturesOnly` is true. New pages set `textOnly` to true. |
| Choice | `color` | White |

Color values are `white`, `lavender`, `mistBlue`, `sage`, `dustyRose` and `iris`. The local palette preference and amber delivery feedback are never stored as card colors.

The required `picturesOnly` flag takes precedence over `textOnly`. The editor sets at most one flag to true. Text pages retain all media. Older readers can ignore the new fields and continue to display artwork.

## Size and validation

Files are limited to 24 MiB, 256 pages, 256 choices per page and 4,096 choices overall. Board and page names allow 120 characters, prompts, labels and captions 500 each, and symbol names 100. Photos must be single images up to 1,024 pixels on each side and 1,000,000 bytes. Recordings must be playable and under 32 seconds and at most 2,000,000 bytes. Media byte limits apply before base64 encoding.

See [BoardDocument.swift](Core/BoardDocument.swift) for validation and [BoardMedia.swift](App/BoardMedia.swift) for device media checks. Future versions must update the version field when introducing incompatible changes.
