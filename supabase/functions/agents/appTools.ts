// The app's own tools, as the app describes them to Jot. Made by the app, not by hand: run it with
// -dumpAppTools (see Jotfolk/Assistant/JotScript.swift) and write its file here.

export const APP_TOOLS: { name: string; description: string; parameters: Record<string, unknown> }[] = [
 {
  "description": "Adds one to-do. Without a page it goes to “Tareas”, their list: right for anything loose, like an errand, a call or an appointment. Give a page only when it's about that very thing and holds its to-dos, or when they say so. For something every day or weekday, one with repeat, not one per day.",
  "name": "create_task",
  "parameters": {
   "properties": {
    "due": {
     "description": "yyyy-MM-dd.",
     "type": "string"
    },
    "minutes": {
     "description": "How long it takes, 15 to 1440. Needs a reminder.",
     "type": "integer"
    },
    "page": {
     "description": "Id of the page about this very thing.",
     "type": "string"
    },
    "past": {
     "description": "Only when they want a day that has already passed.",
     "type": "boolean"
    },
    "priority": {
     "description": "Only when they give it one; never in the text.",
     "enum": [
      "high",
      "medium",
      "low"
     ],
     "type": "string"
    },
    "reminder": {
     "description": "HH:mm on the due day.",
     "type": "string"
    },
    "repeat": {
     "description": "daily, weekdays, weekly or monthly, from the due day.",
     "type": "string"
    },
    "text": {
     "type": "string"
    }
   },
   "required": [
    "text"
   ],
   "type": "object"
  }
 },
 {
  "description": "Makes a database: rows with properties (a project's tasks with status and dates, a reading list, exams), on a page of its own or inside one. It gets exactly the properties you list, in that order. The rows' titles are its first column, called “Name” (“Nombre” in Spanish): never list that one.",
  "name": "create_database",
  "parameters": {
   "properties": {
    "in_page": {
     "description": "Page id to show it in, at the end.",
     "type": "string"
    },
    "parent": {
     "description": "Or the page to put it under.",
     "type": "string"
    },
    "properties": {
     "items": {
      "properties": {
       "name": {
        "type": "string"
       },
       "options": {
        "description": "For select, multi_select and status (to do, in progress, done, in that order).",
        "items": {
         "type": "string"
        },
        "type": "array"
       },
       "type": {
        "enum": [
         "text",
         "number",
         "date",
         "status",
         "select",
         "multi_select",
         "checkbox",
         "url",
         "person"
        ],
        "type": "string"
       }
      },
      "required": [
       "name",
       "type"
      ],
      "type": "object"
     },
     "type": "array"
    },
    "rows": {
     "description": "At most 100 rows.",
     "items": {
      "properties": {
       "draw": {
        "description": "Or what to draw for it.",
        "type": "string"
       },
       "image": {
        "description": "Its cover, seen in a gallery: an image_id.",
        "type": "string"
       },
       "title": {
        "type": "string"
       },
       "values": {
        "description": "Property name → value: text; a number; true or false; a day yyyy-MM-dd or a range yyyy-MM-dd/yyyy-MM-dd; an option's name, or a list of them for multi_select; for person, only names listed in that property.",
        "type": "object"
       }
      },
      "required": [
       "title"
      ],
      "type": "object"
     },
     "type": "array"
    },
    "title": {
     "type": "string"
    }
   },
   "required": [
    "title"
   ],
   "type": "object"
  }
 },
 {
  "description": "Adds rows to a database. Read it first (read_page) to see its properties and options.",
  "name": "add_rows",
  "parameters": {
   "properties": {
    "database": {
     "description": "Database id or title. Omit for the open one.",
     "type": "string"
    },
    "rows": {
     "description": "As in create_database, 100 at most.",
     "items": {
      "properties": {
       "draw": {
        "type": "string"
       },
       "image": {
        "type": "string"
       },
       "title": {
        "type": "string"
       },
       "values": {
        "type": "object"
       }
      },
      "required": [
       "title"
      ],
      "type": "object"
     },
     "type": "array"
    }
   },
   "required": [
    "rows"
   ],
   "type": "object"
  }
 },
 {
  "description": "Changes rows of a database. Only the values given change; null clears one.",
  "name": "update_rows",
  "parameters": {
   "properties": {
    "database": {
     "description": "Database id or title. Omit for the open one.",
     "type": "string"
    },
    "rows": {
     "items": {
      "properties": {
       "row": {
        "description": "The row's id in brackets, or its title.",
        "type": "string"
       },
       "title": {
        "type": "string"
       },
       "values": {
        "description": "As in create_database.",
        "type": "object"
       }
      },
      "required": [
       "row"
      ],
      "type": "object"
     },
     "type": "array"
    }
   },
   "required": [
    "rows"
   ],
   "type": "object"
  }
 },
 {
  "description": "Adds a property (a column) to a database.",
  "name": "add_property",
  "parameters": {
   "properties": {
    "database": {
     "description": "Database id or title. Omit for the open one.",
     "type": "string"
    },
    "name": {
     "type": "string"
    },
    "options": {
     "items": {
      "type": "string"
     },
     "type": "array"
    },
    "type": {
     "enum": [
      "text",
      "number",
      "date",
      "status",
      "select",
      "multi_select",
      "checkbox",
      "url",
      "person"
     ],
     "type": "string"
    }
   },
   "required": [
    "name",
    "type"
   ],
   "type": "object"
  }
 },
 {
  "description": "Moves rows of a database to the Trash (they can be restored). The app asks the person to confirm.",
  "name": "delete_rows",
  "parameters": {
   "properties": {
    "database": {
     "description": "Database id or title. Omit for the open one.",
     "type": "string"
    },
    "rows": {
     "description": "The rows' ids, in brackets in read_page.",
     "items": {
      "type": "string"
     },
     "type": "array"
    }
   },
   "required": [
    "rows"
   ],
   "type": "object"
  }
 },
 {
  "description": "Gives a database's property (a column) another name.",
  "name": "rename_property",
  "parameters": {
   "properties": {
    "database": {
     "description": "Database id or title. Omit for the open one.",
     "type": "string"
    },
    "name": {
     "description": "The name it has.",
     "type": "string"
    },
    "new_name": {
     "type": "string"
    }
   },
   "required": [
    "name",
    "new_name"
   ],
   "type": "object"
  }
 },
 {
  "description": "Changes one of a database's views, or adds one with new. filters and sorts replace those it has; an empty list clears them. read_page shows its views.",
  "name": "set_view",
  "parameters": {
   "properties": {
    "database": {
     "description": "Database id or title. Omit for the open one.",
     "type": "string"
    },
    "filters": {
     "items": {
      "properties": {
       "op": {
        "enum": [
         "contains",
         "doesNotContain",
         "equals",
         "notEquals",
         "greaterThan",
         "lessThan",
         "before",
         "after",
         "isEmpty",
         "isNotEmpty",
         "checked",
         "unchecked"
        ],
        "type": "string"
       },
       "property": {
        "description": "Property name, or Name for the title.",
        "type": "string"
       },
       "value": {
        "description": "A word, number, option's name or day yyyy-MM-dd.",
        "type": "string"
       }
      },
      "required": [
       "property",
       "op"
      ],
      "type": "object"
     },
     "type": "array"
    },
    "group": {
     "description": "Property to group by; empty to stop.",
     "type": "string"
    },
    "new": {
     "description": "Instead of view: the name of a view to add.",
     "type": "string"
    },
    "sorts": {
     "items": {
      "properties": {
       "descending": {
        "type": "boolean"
       },
       "property": {
        "type": "string"
       }
      },
      "required": [
       "property"
      ],
      "type": "object"
     },
     "type": "array"
    },
    "type": {
     "enum": [
      "table",
      "board",
      "calendar",
      "gallery",
      "list",
      "timeline",
      "chart"
     ],
     "type": "string"
    },
    "view": {
     "description": "The view's name; omit for the first.",
     "type": "string"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Lists the pages there are, as a tree with their ids. With kind or favorites, only those, by path.",
  "name": "list_library",
  "parameters": {
   "properties": {
    "favorites": {
     "type": "boolean"
    },
    "inside": {
     "description": "A page id, to see only what is in it.",
     "type": "string"
    },
    "kind": {
     "enum": [
      "folder",
      "page",
      "document",
      "presentation",
      "database",
      "spreadsheet",
      "project",
      "file"
     ],
     "type": "string"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Makes a folder and moves the pages given into it.",
  "name": "make_folder",
  "parameters": {
   "properties": {
    "color": {
     "enum": [
      "sky",
      "sea",
      "leaf",
      "honey",
      "coral",
      "rose",
      "plum",
      "slate",
      "mint",
      "brick",
      "cocoa",
      "night"
     ],
     "type": "string"
    },
    "icon": {
     "description": "An emoji or an icon's name: book, brain, briefcase, calendar, file-text, flag, globe, graduation-cap, heart, leaf, list-todo, star, target…",
     "type": "string"
    },
    "pages": {
     "description": "Ids of the pages to put in it.",
     "items": {
      "type": "string"
     },
     "type": "array"
    },
    "parent": {
     "description": "Page id; omit for the top level.",
     "type": "string"
    },
    "pattern": {
     "enum": [
      "dots",
      "stripes",
      "waves",
      "checks"
     ],
     "type": "string"
    },
    "title": {
     "type": "string"
    }
   },
   "required": [
    "title"
   ],
   "type": "object"
  }
 },
 {
  "description": "Changes a page's or folder's color, icon or pattern (folders only). An empty string takes one off.",
  "name": "set_look",
  "parameters": {
   "properties": {
    "color": {
     "description": "sky, sea, leaf, honey, coral, rose, plum, slate, mint, brick, cocoa, night",
     "type": "string"
    },
    "icon": {
     "description": "An emoji or an icon's name, as in make_folder.",
     "type": "string"
    },
    "page": {
     "description": "The page id.",
     "type": "string"
    },
    "pattern": {
     "description": "dots, stripes, waves, checks",
     "type": "string"
    }
   },
   "required": [
    "page"
   ],
   "type": "object"
  }
 },
 {
  "description": "Adds a page to Favorites or takes it out.",
  "name": "set_favorite",
  "parameters": {
   "properties": {
    "on": {
     "type": "boolean"
    },
    "page": {
     "description": "The page id.",
     "type": "string"
    }
   },
   "required": [
    "page",
    "on"
   ],
   "type": "object"
  }
 },
 {
  "description": "Puts a page right before or after another one, in that one's folder. For the end of a folder, move_page.",
  "name": "place_page",
  "parameters": {
   "properties": {
    "after": {
     "description": "Or the one it goes after.",
     "type": "string"
    },
    "before": {
     "description": "Id of the page it goes before.",
     "type": "string"
    },
    "page": {
     "description": "The page id.",
     "type": "string"
    }
   },
   "required": [
    "page"
   ],
   "type": "object"
  }
 },
 {
  "description": "Copies a page with its subpages, right after it. Databases aren't copied.",
  "name": "duplicate_page",
  "parameters": {
   "properties": {
    "page": {
     "description": "The page id.",
     "type": "string"
    }
   },
   "required": [
    "page"
   ],
   "type": "object"
  }
 },
 {
  "description": "Lists what is in the Trash, with ids.",
  "name": "list_trash",
  "parameters": {
   "properties": {},
   "type": "object"
  }
 },
 {
  "description": "Brings a page back from the Trash, with its subpages.",
  "name": "restore_page",
  "parameters": {
   "properties": {
    "page": {
     "description": "Its id from list_trash, or its exact title.",
     "type": "string"
    }
   },
   "required": [
    "page"
   ],
   "type": "object"
  }
 },
 {
  "description": "Moves every overdue to-do to one of the next five days, filling the lightest days first. The app asks the person first.",
  "name": "spread_late",
  "parameters": {
   "properties": {},
   "type": "object"
  }
 },
 {
  "description": "Reads a spreadsheet's cells: what each shows, and its formula in parentheses.",
  "name": "read_sheet",
  "parameters": {
   "properties": {
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    },
    "range": {
     "description": "Like A1:D20; omit for all of it.",
     "type": "string"
    },
    "sheet": {
     "description": "A sheet's name; omit for the first.",
     "type": "string"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Makes a spreadsheet page: sums, budgets, grades, anything with formulas. For things with a status and dates use create_database.",
  "name": "make_spreadsheet",
  "parameters": {
   "properties": {
    "parent": {
     "description": "Page id; omit for the top level.",
     "type": "string"
    },
    "rows": {
     "description": "Rows from A1, each a list of cells: words, numbers, or formulas with English names and commas, like \"=SUM(B2:B9)\".",
     "items": {
      "items": {
       "type": "string"
      },
      "type": "array"
     },
     "type": "array"
    },
    "sheet": {
     "description": "The sheet's name, in the person's language.",
     "type": "string"
    },
    "title": {
     "type": "string"
    }
   },
   "required": [
    "title",
    "rows"
   ],
   "type": "object"
  }
 },
 {
  "description": "Writes cells of a spreadsheet, keeping how they are drawn. Returns what they show.",
  "name": "write_cells",
  "parameters": {
   "properties": {
    "cells": {
     "items": {
      "properties": {
       "cell": {
        "description": "Like B2.",
        "type": "string"
       },
       "value": {
        "description": "Words, a number or a formula; empty clears it.",
        "type": "string"
       }
      },
      "required": [
       "cell",
       "value"
      ],
      "type": "object"
     },
     "type": "array"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    },
    "sheet": {
     "description": "A sheet's name; omit for the first.",
     "type": "string"
    }
   },
   "required": [
    "cells"
   ],
   "type": "object"
  }
 },
 {
  "description": "Draws a chart of some cells, under them. Include the row of names and the column of labels in the range.",
  "name": "add_chart",
  "parameters": {
   "properties": {
    "kind": {
     "enum": [
      "bars",
      "line",
      "area",
      "donut"
     ],
     "type": "string"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    },
    "range": {
     "description": "Like A1:B7.",
     "type": "string"
    },
    "sheet": {
     "description": "A sheet's name; omit for the first.",
     "type": "string"
    },
    "title": {
     "type": "string"
    }
   },
   "required": [
    "range",
    "kind"
   ],
   "type": "object"
  }
 },
 {
  "description": "Makes a document on paper, like Word's: letters, reports, essays, résumés, contracts, minutes. For notes and study pages, create_page.",
  "name": "make_document",
  "parameters": {
   "properties": {
    "accent": {
     "description": "The headings' color, like #2F5FB3.",
     "type": "string"
    },
    "content": {
     "description": "The whole text in Markdown: #, ## and ### headings, lists, - [ ] boxes, > quotes, tables, **bold**. A line that is only [toc] lists the headings, [page] starts a new page, --- draws a rule. {center}, {right} or {caption} at the start of a line place it. A picture on a line of its own: ![what it shows](its image_id), or ![what it shows](draw: what to draw, in full).",
     "type": "string"
    },
    "cover": {
     "description": "The first page goes without header, footer nor number.",
     "type": "boolean"
    },
    "font": {
     "description": "Only when they ask for one, like Arial or Georgia.",
     "type": "string"
    },
    "font_size": {
     "type": "number"
    },
    "footer": {
     "type": "string"
    },
    "header": {
     "type": "string"
    },
    "heading": {
     "description": "The big title on the first page; omit in a letter.",
     "type": "string"
    },
    "landscape": {
     "type": "boolean"
    },
    "line_spacing": {
     "description": "1, 1.15, 1.5 or 2.",
     "type": "number"
    },
    "look": {
     "description": "modern (work, default), classic (serif, formal letters), editorial (magazine), academic (Times 12, double spaced, APA), plain.",
     "enum": [
      "modern",
      "classic",
      "editorial",
      "academic",
      "plain"
     ],
     "type": "string"
    },
    "margins": {
     "enum": [
      "normal",
      "narrow",
      "wide"
     ],
     "type": "string"
    },
    "page_numbers": {
     "type": "boolean"
    },
    "parent": {
     "description": "Page id; omit for the top level.",
     "type": "string"
    },
    "size": {
     "description": "Omit for the usual one here.",
     "enum": [
      "a4",
      "letter",
      "legal",
      "a5"
     ],
     "type": "string"
    },
    "subtitle": {
     "type": "string"
    },
    "title": {
     "description": "The file's name.",
     "type": "string"
    }
   },
   "required": [
    "title",
    "content"
   ],
   "type": "object"
  }
 },
 {
  "description": "Changes how a document's paper is set up, with make_document's fields, or lays an ordinary page on paper. Its words are changed as any page's.",
  "name": "set_paper",
  "parameters": {
   "properties": {
    "accent": {
     "type": "string"
    },
    "cover": {
     "type": "boolean"
    },
    "font": {
     "type": "string"
    },
    "font_size": {
     "type": "number"
    },
    "footer": {
     "type": "string"
    },
    "header": {
     "type": "string"
    },
    "landscape": {
     "type": "boolean"
    },
    "line_spacing": {
     "type": "number"
    },
    "look": {
     "enum": [
      "modern",
      "classic",
      "editorial",
      "academic",
      "plain"
     ],
     "type": "string"
    },
    "margins": {
     "enum": [
      "normal",
      "narrow",
      "wide"
     ],
     "type": "string"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    },
    "page_numbers": {
     "type": "boolean"
    },
    "size": {
     "enum": [
      "a4",
      "letter",
      "legal",
      "a5"
     ],
     "type": "string"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Makes a presentation, like PowerPoint's. Vary the layouts: a title slide, then one idea per slide, few words, the detail in the notes. When they want pictures, give each slide its own in draw, all in this one call.",
  "name": "make_presentation",
  "parameters": {
   "properties": {
    "accent": {
     "description": "A color of theirs over the theme's, like #2F5FB3.",
     "type": "string"
    },
    "footer": {
     "type": "string"
    },
    "parent": {
     "description": "Page id; omit for the top level.",
     "type": "string"
    },
    "slide_numbers": {
     "type": "boolean"
    },
    "slides": {
     "items": {
      "properties": {
       "author": {
        "type": "string"
       },
       "caption": {
        "type": "string"
       },
       "chart": {
        "properties": {
         "kind": {
          "enum": [
           "columns",
           "bars",
           "line",
           "area",
           "pie",
           "donut"
          ],
          "type": "string"
         },
         "labels": {
          "items": {
           "type": "string"
          },
          "type": "array"
         },
         "series": {
          "items": {
           "properties": {
            "name": {
             "type": "string"
            },
            "values": {
             "items": {
              "type": "number"
             },
             "type": "array"
            }
           },
           "required": [
            "name",
            "values"
           ],
           "type": "object"
          },
          "type": "array"
         }
        },
        "required": [
         "kind",
         "labels",
         "series"
        ],
        "type": "object"
       },
       "draw": {
        "description": "Or one to draw for here, described in full, in English.",
        "type": "string"
       },
       "hidden": {
        "type": "boolean"
       },
       "image": {
        "description": "A picture there is: its image_id, doc id or https address.",
        "type": "string"
       },
       "layout": {
        "description": "title, section and closing: title, subtitle. content: title, text. twoColumns: title, left, right. comparison: title, left_title, left, right_title, right. pictureRight, pictureLeft: title, text, image. pictureFull: title, image. number: number, caption (title, small above). quote: quote, author. table: title, table. chart: title, chart. titleOnly: title.",
        "enum": [
         "title",
         "section",
         "content",
         "twoColumns",
         "comparison",
         "pictureRight",
         "pictureLeft",
         "pictureFull",
         "number",
         "quote",
         "table",
         "chart",
         "titleOnly",
         "closing",
         "blank"
        ],
        "type": "string"
       },
       "left": {
        "type": "string"
       },
       "left_title": {
        "type": "string"
       },
       "notes": {
        "description": "What to say with it, for whoever presents.",
        "type": "string"
       },
       "number": {
        "description": "One big figure, like 82 %.",
        "type": "string"
       },
       "one_by_one": {
        "description": "Its lines come in one at a time.",
        "type": "boolean"
       },
       "quote": {
        "type": "string"
       },
       "right": {
        "type": "string"
       },
       "right_title": {
        "type": "string"
       },
       "subtitle": {
        "type": "string"
       },
       "table": {
        "description": "A Markdown table, small: up to 6 rows and 5 columns.",
        "type": "string"
       },
       "text": {
        "description": "Markdown: 3 to 6 short lines with \"- \", two spaces to go a level in, **bold**.",
        "type": "string"
       },
       "title": {
        "description": "What the slide says, in a few words: a conclusion rather than a topic.",
        "type": "string"
       }
      },
      "required": [
       "layout"
      ],
      "type": "object"
     },
     "type": "array"
    },
    "theme": {
     "description": "paper (warm), swiss (white and red, bold), night (dark), ocean (blue, business), chalk (green board, classes), clay (earthy), mint (fresh, health), berry (elegant).",
     "enum": [
      "paper",
      "swiss",
      "night",
      "ocean",
      "chalk",
      "clay",
      "mint",
      "berry"
     ],
     "type": "string"
    },
    "title": {
     "description": "The file's name.",
     "type": "string"
    },
    "transition": {
     "enum": [
      "none",
      "dissolve",
      "push",
      "cover",
      "zoom",
      "morph"
     ],
     "type": "string"
    }
   },
   "required": [
    "title",
    "slides"
   ],
   "type": "object"
  }
 },
 {
  "description": "Changes a presentation: its slides (only the fields you give), new ones, their order, the theme. read_page numbers them.",
  "name": "edit_slides",
  "parameters": {
   "properties": {
    "accent": {
     "type": "string"
    },
    "footer": {
     "type": "string"
    },
    "order": {
     "description": "All of them, by the number they have now.",
     "items": {
      "type": "integer"
     },
     "type": "array"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    },
    "remove": {
     "description": "By the number they have now.",
     "items": {
      "type": "integer"
     },
     "type": "array"
    },
    "slide_numbers": {
     "type": "boolean"
    },
    "slides": {
     "description": "With make_presentation's fields.",
     "items": {
      "properties": {
       "after": {
        "description": "For a new one: the slide it goes after, 0 for the start.",
        "type": "integer"
       },
       "author": {
        "type": "string"
       },
       "caption": {
        "type": "string"
       },
       "chart": {
        "type": "object"
       },
       "draw": {
        "type": "string"
       },
       "hidden": {
        "type": "boolean"
       },
       "image": {
        "type": "string"
       },
       "layout": {
        "type": "string"
       },
       "left": {
        "type": "string"
       },
       "left_title": {
        "type": "string"
       },
       "notes": {
        "type": "string"
       },
       "number": {
        "type": "string"
       },
       "one_by_one": {
        "type": "boolean"
       },
       "quote": {
        "type": "string"
       },
       "right": {
        "type": "string"
       },
       "right_title": {
        "type": "string"
       },
       "slide": {
        "description": "Its number; omit it for a new one.",
        "type": "integer"
       },
       "subtitle": {
        "type": "string"
       },
       "table": {
        "type": "string"
       },
       "text": {
        "type": "string"
       },
       "title": {
        "type": "string"
       }
      },
      "type": "object"
     },
     "type": "array"
    },
    "theme": {
     "enum": [
      "paper",
      "swiss",
      "night",
      "ocean",
      "chalk",
      "clay",
      "mint",
      "berry"
     ],
     "type": "string"
    },
    "transition": {
     "enum": [
      "none",
      "dissolve",
      "push",
      "cover",
      "zoom",
      "morph"
     ],
     "type": "string"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Draws a board, laid out by itself: a mind_map (the first item in the middle), a flow, columns of notes (an item with others under it is a column) or free notes, with pictures if they fit. With page, adds to the board there, changes the things whose id it has (read_page gives them) or removes them.",
  "name": "make_board",
  "parameters": {
   "properties": {
    "items": {
     "items": {
      "properties": {
       "color": {
        "enum": [
         "ink",
         "honey",
         "coral",
         "rose",
         "violet",
         "sky",
         "teal",
         "sage",
         "paper"
        ],
        "type": "string"
       },
       "draw": {
        "description": "Or one to draw for here, described in full, in English.",
        "type": "string"
       },
       "id": {
        "description": "Any short name, for the others to point at it.",
        "type": "string"
       },
       "image": {
        "description": "A picture there is: its image_id, doc id or https address.",
        "type": "string"
       },
       "kind": {
        "enum": [
         "shape",
         "note",
         "text",
         "section"
        ],
        "type": "string"
       },
       "page": {
        "description": "A page id, to show it as a card.",
        "type": "string"
       },
       "shape": {
        "enum": [
         "rectangle",
         "pill",
         "ellipse",
         "diamond",
         "triangle",
         "star"
        ],
        "type": "string"
       },
       "text": {
        "type": "string"
       },
       "to": {
        "description": "Arrows from it: an id, or “id: what the arrow says”.",
        "items": {
         "type": "string"
        },
        "type": "array"
       },
       "under": {
        "description": "The id it hangs from.",
        "type": "string"
       }
      },
      "type": "object"
     },
     "type": "array"
    },
    "page": {
     "description": "The board there is, instead of a new one.",
     "type": "string"
    },
    "parent": {
     "description": "Page id; omit for the top level.",
     "type": "string"
    },
    "remove": {
     "items": {
      "type": "string"
     },
     "type": "array"
    },
    "style": {
     "enum": [
      "mind_map",
      "flow",
      "columns",
      "free"
     ],
     "type": "string"
    },
    "title": {
     "type": "string"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Joins pages into the first one, in order, each under its name. The others go to the Trash.",
  "name": "merge_pages",
  "parameters": {
   "properties": {
    "pages": {
     "description": "Their ids, in order.",
     "items": {
      "type": "string"
     },
     "type": "array"
    },
    "title": {
     "description": "A new name for it all.",
     "type": "string"
    }
   },
   "required": [
    "pages"
   ],
   "type": "object"
  }
 },
 {
  "description": "Makes a long page into several, one for each of its headings, inside it.",
  "name": "split_page",
  "parameters": {
   "properties": {
    "level": {
     "description": "By which headings, 1 to 3.",
     "type": "integer"
    },
    "page": {
     "type": "string"
    }
   },
   "required": [
    "page"
   ],
   "type": "object"
  }
 },
 {
  "description": "Changes a word or a phrase in every page at once, titles too, or only inside one. In one page, replace_text.",
  "name": "replace_everywhere",
  "parameters": {
   "properties": {
    "find": {
     "type": "string"
    },
    "inside": {
     "description": "A folder's or page's id.",
     "type": "string"
    },
    "partly": {
     "description": "Also inside longer words.",
     "type": "boolean"
    },
    "replace": {
     "type": "string"
    }
   },
   "required": [
    "find",
    "replace"
   ],
   "type": "object"
  }
 },
 {
  "description": "What they did between two days (the last seven, without them): to-dos done and left, pages made and changed, rows added. For a review of the day, the week or the month.",
  "name": "look_back",
  "parameters": {
   "properties": {
    "from": {
     "description": "yyyy-MM-dd",
     "type": "string"
    },
    "to": {
     "type": "string"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Takes the person to a place of the app and leaves them there: when they ask to open, show or go to something, or when what you made is best seen in its place. You don't need it to work: your cursor goes by itself to what you read and write.",
  "name": "open_place",
  "parameters": {
   "properties": {
    "day": {
     "description": "For the calendar, yyyy-MM-dd.",
     "type": "string"
    },
    "page": {
     "description": "Its id; for smart_folder or agent, its id or name.",
     "type": "string"
    },
    "place": {
     "enum": [
      "page",
      "folder",
      "projects",
      "calendar",
      "trash",
      "smart_folder",
      "agent"
     ],
     "type": "string"
    },
    "view": {
     "description": "For the calendar.",
     "enum": [
      "agenda",
      "week",
      "month",
      "year"
     ],
     "type": "string"
    }
   },
   "required": [
    "place"
   ],
   "type": "object"
  }
 },
 {
  "description": "What the person has on screen now: where they are and the buttons there, by the names on them. Look before saying you can't do something in the app.",
  "name": "look_at_screen",
  "parameters": {
   "properties": {},
   "type": "object"
  }
 },
 {
  "description": "Presses a button of the app as their finger would, and leaves them looking at what it opens: a project's Preview, Run, Export, New Task, History, Comments, Close… Its answer says what's on screen after.",
  "name": "press_button",
  "parameters": {
   "properties": {
    "button": {
     "description": "Its name, as it's written or as they say it.",
     "type": "string"
    },
    "page": {
     "description": "Id of the page it's on, to open it first.",
     "type": "string"
    }
   },
   "required": [
    "button"
   ],
   "type": "object"
  }
 },
 {
  "description": "Finds real places on the device's map: a shop, a clinic, a restaurant, an address, how far something is, around the person or near a spot you name. It shows them in the thread on a map, with the way there, so don't list them again: say which you'd pick and why. It's free, exact and instant: never a web search for what's near or where something is. It doesn't know prices, stock or opening hours.",
  "name": "find_places",
  "parameters": {
   "properties": {
    "most": {
     "description": "1 to 6; 4 when omitted.",
     "type": "integer"
    },
    "near": {
     "description": "A city, postal code or address; omit it for where the person is.",
     "type": "string"
    },
    "what": {
     "description": "As typed in a map: “Walmart”, “farmacia 24 horas”.",
     "type": "string"
    }
   },
   "required": [
    "what"
   ],
   "type": "object"
  }
 },
 {
  "description": "The city, region, postal code and country the person is in now. Only when what they've asked for depends on it and they haven't said it (the weather, local news, rents, a delivery, taxes); for places near them, find_places is enough. Don't note it down unless they ask.",
  "name": "where_they_are",
  "parameters": {
   "properties": {},
   "type": "object"
  }
 },
 {
  "description": "Makes a folder in Projects that fills itself with the pages that match.",
  "name": "make_smart_folder",
  "parameters": {
   "properties": {
    "color": {
     "enum": [
      "sky",
      "sea",
      "leaf",
      "honey",
      "coral",
      "rose",
      "plum",
      "slate",
      "mint",
      "brick",
      "cocoa",
      "night"
     ],
     "type": "string"
    },
    "filters": {
     "description": "tasks: with to-dos left; late: with overdue ones; week: edited this week.",
     "items": {
      "enum": [
       "tasks",
       "late",
       "favorites",
       "week",
       "checklists",
       "papers",
       "decks",
       "meetings",
       "databases",
       "sheets",
       "drawings",
       "code",
       "shared"
      ],
      "type": "string"
     },
     "type": "array"
    },
    "inside": {
     "description": "Only what's under this page or folder (id).",
     "type": "string"
    },
    "title": {
     "description": "Its name.",
     "type": "string"
    },
    "words": {
     "description": "Words the pages must have.",
     "type": "string"
    }
   },
   "required": [
    "title"
   ],
   "type": "object"
  }
 },
 {
  "description": "Removes a folder that fills itself. The pages it showed stay where they are.",
  "name": "remove_smart_folder",
  "parameters": {
   "properties": {
    "folder": {
     "description": "Its id or name.",
     "type": "string"
    }
   },
   "required": [
    "folder"
   ],
   "type": "object"
  }
 },
 {
  "description": "Puts a page on the web, where anyone with the link can read it, or takes it off. Only when the person asks; the app asks them to confirm.",
  "name": "publish_page",
  "parameters": {
   "properties": {
    "on": {
     "description": "False to take it off the web.",
     "type": "boolean"
    },
    "page": {
     "description": "The page's id.",
     "type": "string"
    }
   },
   "required": [
    "page"
   ],
   "type": "object"
  }
 },
 {
  "description": "The comments on a page: who said what, and which threads are resolved.",
  "name": "read_comments",
  "parameters": {
   "properties": {
    "page": {
     "description": "The page's id.",
     "type": "string"
    }
   },
   "required": [
    "page"
   ],
   "type": "object"
  }
 },
 {
  "description": "Leaves a comment on a page, or answers one, in the person's name and voice. The app asks them to confirm.",
  "name": "add_comment",
  "parameters": {
   "properties": {
    "answers": {
     "description": "The id of the comment it answers.",
     "type": "string"
    },
    "page": {
     "description": "The page's id.",
     "type": "string"
    },
    "text": {
     "type": "string"
    }
   },
   "required": [
    "page",
    "text"
   ],
   "type": "object"
  }
 },
 {
  "description": "Changes one of the person's agents: its name, the look of its cursor, its task, its schedule or whether it may write. Give only what changes.",
  "name": "update_agent",
  "parameters": {
   "properties": {
    "agent": {
     "description": "Its id or name.",
     "type": "string"
    },
    "at": {
     "description": "For day or week: HH:MM.",
     "type": "string"
    },
    "can_write": {
     "type": "boolean"
    },
    "color": {
     "enum": [
      "tangerine",
      "violet",
      "pink",
      "green",
      "lime",
      "red",
      "aqua",
      "night",
      "pearl"
     ],
     "type": "string"
    },
    "days": {
     "description": "For week: 1 (Monday) to 7 (Sunday).",
     "items": {
      "type": "integer"
     },
     "type": "array"
    },
    "every": {
     "description": "When it works by itself.",
     "enum": [
      "never",
      "hour",
      "day",
      "week"
     ],
     "type": "string"
    },
    "instructions": {
     "description": "Its whole new brief; it replaces the one it has.",
     "type": "string"
    },
    "name": {
     "description": "A new name.",
     "type": "string"
    },
    "shape": {
     "enum": [
      "arrow",
      "drop",
      "bubble",
      "gem",
      "leaf",
      "pencil",
      "spark"
     ],
     "type": "string"
    }
   },
   "required": [
    "agent"
   ],
   "type": "object"
  }
 },
 {
  "description": "Stops what one of the person's agents is doing now.",
  "name": "stop_agent",
  "parameters": {
   "properties": {
    "agent": {
     "description": "Its id or name.",
     "type": "string"
    }
   },
   "required": [
    "agent"
   ],
   "type": "object"
  }
 },
 {
  "description": "Deletes one of the person's agents with its thread, for good. What it wrote stays. The app asks the person to confirm.",
  "name": "delete_agent",
  "parameters": {
   "properties": {
    "agent": {
     "description": "Its id or name.",
     "type": "string"
    }
   },
   "required": [
    "agent"
   ],
   "type": "object"
  }
 },
 {
  "description": "Notes down something lasting about the person, for you and all their agents: who they are, their people, how they like things done, what they're in the middle of. Always when they ask you to remember something of them; and by yourself, along with the work, when they tell you something of that kind or correct you on how they like things. Not what's passing, nor what their pages say. Never passwords, codes or cards; nor their health, beliefs or money, nor what's private to others, unless they ask. They see and erase it in Account, Agents.",
  "name": "remember_person",
  "parameters": {
   "properties": {
    "add": {
     "description": "One short sentence each, in their language, understood by itself: “Prefiere las reuniones por la mañana”.",
     "items": {
      "type": "string"
     },
     "type": "array"
    },
    "forget": {
     "description": "Those that no longer hold, by id or words. To correct one, forget it and add it right in the same call.",
     "items": {
      "type": "string"
     },
     "type": "array"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Leaves a page in the thread as a file, for them to open, send or save. A folder or a project goes whole, in a zip.",
  "name": "export_page",
  "parameters": {
   "properties": {
    "as": {
     "description": "Omit it for the page's own kind.",
     "enum": [
      "pdf",
      "word",
      "powerpoint",
      "excel",
      "csv",
      "markdown"
     ],
     "type": "string"
    },
    "page": {
     "description": "Its id; omit it for the open one.",
     "type": "string"
    }
   },
   "required": [],
   "type": "object"
  }
 },
 {
  "description": "Makes a page of a file they've sent here, as it is: Word, PowerPoint, Excel, CSV, PDF or text.",
  "name": "import_file",
  "parameters": {
   "properties": {
    "as_database": {
     "description": "A table's rows as a database.",
     "type": "boolean"
    },
    "file": {
     "description": "Its name.",
     "type": "string"
    },
    "inside": {
     "description": "The page or folder it goes in (id).",
     "type": "string"
    },
    "title": {
     "description": "Another title for the page.",
     "type": "string"
    }
   },
   "required": [],
   "type": "object"
  }
 },
 {
  "description": "Exact answers from their databases and spreadsheets, each a table by its name. sql to ask them; or js to compute: data(\"Name\") gives its rows, show(x) gives x back. For any sum, average, count, date or statistic you'd do in your head. With neither, it lists the tables and their columns.",
  "name": "work_out",
  "parameters": {
   "properties": {
    "js": {
     "description": "JavaScript.",
     "type": "string"
    },
    "sql": {
     "description": "One SELECT.",
     "type": "string"
    }
   },
   "required": [],
   "type": "object"
  }
 },
 {
  "description": "Draws numbers exactly, as a picture whose id goes in any image. Slides and spreadsheets have their own charts.",
  "name": "draw_chart",
  "parameters": {
   "properties": {
    "kind": {
     "enum": [
      "columns",
      "bars",
      "line",
      "area",
      "pie",
      "donut"
     ],
     "type": "string"
    },
    "labels": {
     "items": {
      "type": "string"
     },
     "type": "array"
    },
    "series": {
     "description": "One value for each label.",
     "items": {
      "properties": {
       "name": {
        "type": "string"
       },
       "values": {
        "items": {
         "type": "number"
        },
        "type": "array"
       }
      },
      "required": [
       "values"
      ],
      "type": "object"
     },
     "type": "array"
    },
    "title": {
     "description": "What it says.",
     "type": "string"
    }
   },
   "required": [
    "kind",
    "labels",
    "series"
   ],
   "type": "object"
  }
 },
 {
  "description": "How a page was before: its versions, by number. With back_to, it's as it was again.",
  "name": "page_versions",
  "parameters": {
   "properties": {
    "back_to": {
     "type": "integer"
    },
    "page": {
     "description": "Its id.",
     "type": "string"
    }
   },
   "required": [
    "page"
   ],
   "type": "object"
  }
 },
 {
  "description": "Takes back all of the last thing you did in their pages.",
  "name": "undo_work",
  "parameters": {
   "properties": {},
   "required": [],
   "type": "object"
  }
 },
 {
  "description": "Finds what was said in any thread or call of theirs, however long ago.",
  "name": "recall",
  "parameters": {
   "properties": {
    "words": {
     "description": "One or two words of it.",
     "type": "string"
    }
   },
   "required": [
    "words"
   ],
   "type": "object"
  }
 },
 {
  "description": "Works on a picture there is and gives another, whose id goes in any image. Never to draw something new.",
  "name": "edit_picture",
  "parameters": {
   "properties": {
    "do": {
     "description": "In order. cut_out: without its background; join: with the others, in one.",
     "items": {
      "enum": [
       "black_and_white",
       "sepia",
       "improve",
       "cut_out",
       "square",
       "wide",
       "tall",
       "round",
       "turn",
       "mirror",
       "caption",
       "join"
      ],
      "type": "string"
     },
     "type": "array"
    },
    "image": {
     "description": "Its id.",
     "type": "string"
    },
    "others": {
     "description": "For join: their ids.",
     "items": {
      "type": "string"
     },
     "type": "array"
    },
    "text": {
     "description": "For caption.",
     "type": "string"
    }
   },
   "required": [
    "image",
    "do"
   ],
   "type": "object"
  }
 },
 {
  "description": "A QR code, as a picture whose id goes in any image.",
  "name": "make_qr",
  "parameters": {
   "properties": {
    "text": {
     "description": "The link or the words in it.",
     "type": "string"
    }
   },
   "required": [
    "text"
   ],
   "type": "object"
  }
 },
 {
  "description": "What's in their phone's calendar from one day to another, with their to-dos at an hour and the time left free.",
  "name": "their_calendar",
  "parameters": {
   "properties": {
    "from": {
     "description": "yyyy-MM-dd.",
     "type": "string"
    },
    "to": {
     "description": "yyyy-MM-dd.",
     "type": "string"
    }
   },
   "required": [
    "from"
   ],
   "type": "object"
  }
 },
 {
  "description": "Puts an event in their phone's calendar, only when they ask for one: something to do is create_task.",
  "name": "add_event",
  "parameters": {
   "properties": {
    "alert": {
     "description": "Minutes before.",
     "type": "integer"
    },
    "from": {
     "description": "yyyy-MM-dd HH:mm; only the day for one that lasts all of it.",
     "type": "string"
    },
    "notes": {
     "description": "",
     "type": "string"
    },
    "place": {
     "description": "",
     "type": "string"
    },
    "repeat": {
     "enum": [
      "daily",
      "weekly",
      "monthly",
      "yearly"
     ],
     "type": "string"
    },
    "title": {
     "description": "",
     "type": "string"
    },
    "to": {
     "description": "The same; an hour later when omitted.",
     "type": "string"
    }
   },
   "required": [
    "title",
    "from"
   ],
   "type": "object"
  }
 },
 {
  "description": "Leaves a mail, a message, a WhatsApp or a call ready, for them to send with a tap: you never send it. Written whole, in their voice.",
  "name": "prepare_message",
  "parameters": {
   "properties": {
    "by": {
     "enum": [
      "mail",
      "message",
      "whatsapp",
      "call"
     ],
     "type": "string"
    },
    "subject": {
     "description": "For a mail.",
     "type": "string"
    },
    "text": {
     "description": "",
     "type": "string"
    },
    "to": {
     "description": "Addresses, or numbers with their country; a name when that's all there is.",
     "items": {
      "type": "string"
     },
     "type": "array"
    }
   },
   "required": [
    "by"
   ],
   "type": "object"
  }
 },
 {
  "description": "Has an agent do something by itself each time something happens, with the app open: a to-do late or ticked; a row new in a table, or answered in its form; a page new in a folder; a page or a row changed. Only when they ask for each time, not for once. With nothing, it lists what there is.",
  "name": "watch",
  "parameters": {
   "properties": {
    "agent": {
     "description": "Another's name; omitted, you.",
     "type": "string"
    },
    "do": {
     "description": "What to do then, whole.",
     "type": "string"
    },
    "place": {
     "description": "Id of the table, folder or page; to-dos can go without it, for all.",
     "type": "string"
    },
    "stop": {
     "description": "Id of one they want no more.",
     "type": "string"
    },
    "when": {
     "enum": [
      "late_task",
      "done_task",
      "new_row",
      "new_page",
      "change"
     ],
     "type": "string"
    }
   },
   "required": [],
   "type": "object"
  }
 },
 {
  "description": "Changes one block of a page: its words, its type, or a to-do's check. Several lines become that block and new ones right after it.",
  "name": "edit_block",
  "parameters": {
   "properties": {
    "block": {
     "description": "Its id in brackets, like a3f9c.",
     "type": "string"
    },
    "checked": {
     "description": "For a to-do.",
     "type": "boolean"
    },
    "language": {
     "description": "For a code block.",
     "type": "string"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    },
    "text": {
     "description": "Its new words, whole, not only what changes. **bold**, *italic* and ==highlight== become formatting. A table whole, in Markdown.",
     "type": "string"
    },
    "type": {
     "enum": [
      "paragraph",
      "heading1",
      "heading2",
      "heading3",
      "bulleted",
      "numbered",
      "todo",
      "toggle",
      "quote",
      "callout"
     ],
     "type": "string"
    }
   },
   "required": [
    "block"
   ],
   "type": "object"
  }
 },
 {
  "description": "Puts new blocks in a page, right after one of its blocks or at its top.",
  "name": "insert_blocks",
  "parameters": {
   "properties": {
    "after": {
     "description": "Id of the block they go after, or \"top\".",
     "type": "string"
    },
    "blocks": {
     "items": {
      "properties": {
       "answer": {
        "description": "For toggle: what it hides, like an answer.",
        "type": "string"
       },
       "draw": {
        "description": "Or one to draw for here, described in full, in English.",
        "type": "string"
       },
       "due": {
        "description": "For todo: yyyy-MM-dd.",
        "type": "string"
       },
       "image": {
        "description": "A picture there is: its image_id, doc id or https address.",
        "type": "string"
       },
       "language": {
        "description": "For code, like swift or json; its text is then the code itself, whole, without fences.",
        "type": "string"
       },
       "text": {
        "description": "Its words, without a leading \"- \" or \"## \". **bold**, *italic* and ==highlight== become formatting. A table whole, in Markdown. For image: what it shows.",
        "type": "string"
       },
       "type": {
        "enum": [
         "paragraph",
         "heading2",
         "heading3",
         "bulleted",
         "numbered",
         "todo",
         "toggle",
         "quote",
         "callout",
         "table",
         "code",
         "image"
        ],
        "type": "string"
       }
      },
      "required": [
       "type"
      ],
      "type": "object"
     },
     "type": "array"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    }
   },
   "required": [
    "after",
    "blocks"
   ],
   "type": "object"
  }
 },
 {
  "description": "Removes blocks from a page. What is indented under one stays unless you list it too.",
  "name": "delete_blocks",
  "parameters": {
   "properties": {
    "blocks": {
     "description": "Their ids.",
     "items": {
      "type": "string"
     },
     "type": "array"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    }
   },
   "required": [
    "blocks"
   ],
   "type": "object"
  }
 },
 {
  "description": "Moves blocks of a page, keeping their order, to right after another or to the top.",
  "name": "move_blocks",
  "parameters": {
   "properties": {
    "after": {
     "description": "Id of the block they go after, or \"top\".",
     "type": "string"
    },
    "blocks": {
     "description": "Their ids.",
     "items": {
      "type": "string"
     },
     "type": "array"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    }
   },
   "required": [
    "blocks",
    "after"
   ],
   "type": "object"
  }
 },
 {
  "description": "Replaces a word or phrase wherever it appears in a page (ignoring case and accents), keeping the formatting.",
  "name": "replace_text",
  "parameters": {
   "properties": {
    "all": {
     "description": "False: only the first.",
     "type": "boolean"
    },
    "find": {
     "description": "The exact words.",
     "type": "string"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    },
    "replace": {
     "description": "Empty deletes them.",
     "type": "string"
    }
   },
   "required": [
    "find",
    "replace"
   ],
   "type": "object"
  }
 },
 {
  "description": "Reads one file of a code project by its path, whole, with its line count and what it declares. For a long file, read part of it with from_line and to_line.",
  "name": "read_file",
  "parameters": {
   "properties": {
    "from_line": {
     "description": "From 1.",
     "type": "integer"
    },
    "path": {
     "description": "Like Views/ContentView.swift.",
     "type": "string"
    },
    "project": {
     "description": "Project page id; omit for this job's project or the open page's.",
     "type": "string"
    },
    "to_line": {
     "type": "integer"
    }
   },
   "required": [
    "path"
   ],
   "type": "object"
  }
 },
 {
  "description": "Writes a file of a code project, whole: creates it, with the folders its path needs, or rewrites it in place. Never a placeholder. A long one (over 150 lines) goes in pieces, in order: each after the first with append true, and all but the last with more true. A picture file (img/hero.jpg) is made with image or draw instead of content.",
  "name": "write_file",
  "parameters": {
   "properties": {
    "append": {
     "description": "Adds to its end instead of replacing it.",
     "type": "boolean"
    },
    "content": {
     "description": "The whole file.",
     "type": "string"
    },
    "draw": {
     "description": "Or one to draw for here, described in full, in English.",
     "type": "string"
    },
    "image": {
     "description": "A picture there is: its image_id, doc id or https address.",
     "type": "string"
    },
    "more": {
     "description": "More pieces of it to come.",
     "type": "boolean"
    },
    "path": {
     "description": "Like Sources/Model.swift or README.md.",
     "type": "string"
    },
    "project": {
     "description": "Project page id; omit for this job's project or the open page's. An empty page becomes one.",
     "type": "string"
    }
   },
   "required": [
    "path"
   ],
   "type": "object"
  }
 },
 {
  "description": "Runs a web page of a code project in a real browser engine and answers what happened: errors and console messages with their file and line, its title, how many elements it has and the start of its text. Call it after writing HTML, CSS or JavaScript, and fix what it reports before saying it works. A .js file runs inside an empty page.",
  "name": "check_web",
  "parameters": {
   "properties": {
    "path": {
     "description": "Like games/snake.html; omit for index.html.",
     "type": "string"
    },
    "project": {
     "description": "Project page id; omit for this job's project or the open page's.",
     "type": "string"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Reads the text of a PDF, a Word, PowerPoint or Excel file, a photo or an audio transcript: one attached in this chat, or one in a page (shown there with its doc id). Long ones come in parts: read on with from. In a long PDF, use find for where a topic is, then read those pages whole. Read all a task needs before writing from it.",
  "name": "read_document",
  "parameters": {
   "properties": {
    "document": {
     "description": "The doc id, or the file's name. Omit when there is only one.",
     "type": "string"
    },
    "find": {
     "description": "Words to look for: gives the pages with them, with excerpts.",
     "type": "string"
    },
    "from": {
     "description": "First page to read, from 1.",
     "type": "integer"
    },
    "to": {
     "description": "Last page; as far as fits when omitted.",
     "type": "integer"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Reads a page as the app has it, with the id of every block in brackets, for the tools that change blocks (edit_block, insert_blocks, delete_blocks, move_blocks). Only to read, read_page is enough.",
  "name": "read_blocks",
  "parameters": {
   "properties": {
    "find": {
     "description": "Only what's around these words: for one thing in a long page or a meeting.",
     "type": "string"
    },
    "page": {
     "description": "The page id (or exact title).",
     "type": "string"
    },
    "part": {
     "description": "Which part of a long page, from 1.",
     "type": "integer"
    }
   },
   "required": [
    "page"
   ],
   "type": "object"
  }
 },
 {
  "description": "Shows a code project: every file and folder by path, with its page id and size, and a map of what each file declares and which other files it uses. Read this map instead of opening every file. A project is a page whose subpages are named like files (index.html, README.md).",
  "name": "read_project",
  "parameters": {
   "properties": {
    "project": {
     "description": "The project page's id; omit for this job's project or the project of the open page.",
     "type": "string"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Changes an existing to-do in what only the app keeps: the hour of its reminder, how long it takes, its repeat, its priority or its alarm. Its words and its day too, if they go together. The app asks the person first when they haven't named it.",
  "name": "set_reminder",
  "parameters": {
   "properties": {
    "alarm": {
     "description": "Rings as an alarm. Needs a reminder.",
     "type": "boolean"
    },
    "done": {
     "type": "boolean"
    },
    "due": {
     "description": "yyyy-MM-dd; empty removes it.",
     "type": "string"
    },
    "minutes": {
     "description": "How long it takes, 15 to 1440; 0 removes it.",
     "type": "integer"
    },
    "page": {
     "description": "Page id, to tell apart to-dos with the same text.",
     "type": "string"
    },
    "past": {
     "description": "Only when they want a day that has already passed.",
     "type": "boolean"
    },
    "priority": {
     "enum": [
      "high",
      "medium",
      "low",
      "none"
     ],
     "type": "string"
    },
    "reminder": {
     "description": "HH:mm; empty removes it.",
     "type": "string"
    },
    "repeat": {
     "description": "daily, weekdays, weekly or monthly; empty stops it.",
     "type": "string"
    },
    "task": {
     "description": "The to-do's id from list_tasks, or its exact text.",
     "type": "string"
    },
    "text": {
     "description": "New text.",
     "type": "string"
    }
   },
   "required": [
    "task"
   ],
   "type": "object"
  }
 },
 {
  "description": "Puts a picture in something there is: a page, a document, a slide, a board, or across a page's top as its cover.",
  "name": "place_image",
  "parameters": {
   "properties": {
    "after": {
     "description": "Id of the block it goes after, or \"top\"; in a presentation, the slide's number. Omit for the end.",
     "type": "string"
    },
    "as": {
     "description": "block by default.",
     "enum": [
      "block",
      "cover"
     ],
     "type": "string"
    },
    "draw": {
     "description": "Or one to draw for here, described in full, in English.",
     "type": "string"
    },
    "image": {
     "description": "A picture there is: its image_id, doc id or https address.",
     "type": "string"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    },
    "words": {
     "description": "What it shows.",
     "type": "string"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Saves a web page into the notes as a new page: its card on top, then its own text, faithfully. For when they want to keep or clip a page or an article: never retype one. A short summary can go at the top afterwards, with insert_blocks.",
  "name": "save_link",
  "parameters": {
   "properties": {
    "parent": {
     "description": "Page id; omit for the top level.",
     "type": "string"
    },
    "title": {
     "description": "Omit for the page's own.",
     "type": "string"
    },
    "url": {
     "description": "The page's address.",
     "type": "string"
    }
   },
   "required": [
    "url"
   ],
   "type": "object"
  }
 },
 {
  "description": "A real browser inside the app, in front of the person, for what read_link can't do: pages behind a sign in, forms, searches inside a site, shops, bookings. For a public article, read_link is quicker. Each answer brings the page in lines, with a number in brackets for what can be used on it: that's its ref. Numbers change with the page: use the last answer's. Actions: open (address), search (text, on the web), read (the page again, another part, or only about something), press (ref, or refs), write (ref, text; send presses Return after), choose (ref, option; it checks things too), scroll (to load more), back, tabs (yours, with their numbers), go_tab and close_tab (tab), code (ref: the person writes in the app the code they've been sent, and it goes in that field), hand_over (why: they do a step only they can do, and you go on after), close. Pictures come with a number too, for show_results.",
  "name": "use_browser",
  "parameters": {
   "properties": {
    "about": {
     "description": "For read, in a long page: brings only the lines about this.",
     "type": "string"
    },
    "action": {
     "enum": [
      "open",
      "search",
      "read",
      "press",
      "write",
      "choose",
      "scroll",
      "back",
      "tabs",
      "go_tab",
      "close_tab",
      "code",
      "hand_over",
      "close"
     ],
     "type": "string"
    },
    "address": {
     "type": "string"
    },
    "new_tab": {
     "description": "For open: keeps the page you're on.",
     "type": "boolean"
    },
    "option": {
     "description": "As it's written.",
     "type": "string"
    },
    "part": {
     "description": "For read, from 1.",
     "type": "integer"
    },
    "ref": {
     "type": "integer"
    },
    "refs": {
     "description": "Several of the same in one go, like every Delete of a list.",
     "items": {
      "type": "integer"
     },
     "type": "array"
    },
    "send": {
     "type": "boolean"
    },
    "tab": {
     "type": "integer"
    },
    "text": {
     "type": "string"
    },
    "up": {
     "description": "For scroll.",
     "type": "boolean"
    },
    "why": {
     "description": "What they have to do, in a few words in their language.",
     "type": "string"
    }
   },
   "required": [
    "action"
   ],
   "type": "object"
  }
 },
 {
  "description": "Signs in to the site on screen. You never see the password: the app writes the one the person keeps, after their face, or asks them for it in a card of its own. Go to the site's sign-in page first.",
  "name": "sign_in",
  "parameters": {
   "properties": {
    "user": {
     "description": "Which one, when the person has several on that site.",
     "type": "string"
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Shows what was found as cards in the thread, with pictures, prices and links: products, places, homes, recipes, articles, videos… Use it instead of a list in words. Pictures and links go by the numbers use_browser gave in this request, or with the link.",
  "name": "show_results",
  "parameters": {
   "properties": {
    "items": {
     "items": {
      "properties": {
       "badge": {
        "description": "Two or three words to set one apart, like “La más barata”. On one or two at most.",
        "type": "string"
       },
       "before": {
        "description": "The price it had, if it's reduced.",
        "type": "string"
       },
       "card": {
        "description": "Id of one a helper found: nothing else is needed.",
        "type": "string"
       },
       "detail": {
        "description": "A short line: stars, when it arrives, where it is, why this one.",
        "type": "string"
       },
       "facts": {
        "description": "For look one: what's worth knowing of it.",
        "items": {
         "properties": {
          "name": {
           "type": "string"
          },
          "value": {
           "type": "string"
          }
         },
         "type": "object"
        },
        "type": "array"
       },
       "link": {
        "description": "Its address, when there's no ref. Its picture is found by itself.",
        "type": "string"
       },
       "picture": {
        "description": "The number of its picture.",
        "type": "integer"
       },
       "price": {
        "description": "As written, with its currency.",
        "type": "string"
       },
       "ref": {
        "description": "The number of its link.",
        "type": "integer"
       },
       "title": {
        "type": "string"
       }
      },
      "type": "object"
     },
     "type": "array"
    },
    "look": {
     "description": "cards: side by side, for what's chosen by its picture. list: one under another, for articles or places. one: a single thing in full, with its facts.",
     "enum": [
      "cards",
      "list",
      "one"
     ],
     "type": "string"
    },
    "title": {
     "description": "A few words over them, if any.",
     "type": "string"
    }
   },
   "required": [
    "items"
   ],
   "type": "object"
  }
 },
 {
  "description": "Calls two to four helpers to work at the same time, for this job only, each on a part that needs looking on the web: the same thing in several shops, flights while another finds hotels, several subjects. Each browses in its own tab without the person's accounts, can't sign in, buy nor ask, and sees neither this conversation nor the notes: give each all it needs in its task, and nothing private. You get their reports, and card ids for show_results. Each costs as much as an answer: not for one thing, nor for what a single page says.",
  "name": "work_together",
  "parameters": {
   "properties": {
    "helpers": {
     "items": {
      "properties": {
       "name": {
        "description": "One or two words, in the person's language: “Vuelos”.",
        "type": "string"
       },
       "task": {
        "description": "The whole of it, with every detail and what to bring back, in the person's language.",
        "type": "string"
       }
      },
      "required": [
       "name",
       "task"
      ],
      "type": "object"
     },
     "type": "array"
    }
   },
   "required": [
    "helpers"
   ],
   "type": "object"
  }
 }
];
