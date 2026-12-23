// The app's own tools, as the app describes them to Jot. Made by the app, not by hand: run it with
// -dumpAppTools (see Jotfolk/Assistant/JotScript.swift) and write its file here.

export const APP_TOOLS: { name: string; description: string; parameters: Record<string, unknown> }[] = [
 {
  "description": "Adds one to-do, optionally with a due day, a reminder time, a repeat and a priority. Without a page it goes to “Tareas”, the person's list, which is right for anything loose: an errand, a call, an appointment. Give a page only when it's about that very thing and holds its to-dos, or when they say so. For something every day or every weekday, make one to-do with repeat, not one per day. A day that has passed is refused unless past is true.",
  "name": "create_task",
  "parameters": {
   "properties": {
    "due": {
     "description": "Due day, yyyy-MM-dd.",
     "type": "string"
    },
    "minutes": {
     "description": "How long it takes, 15 to 1440. Needs a reminder time.",
     "type": "integer"
    },
    "page": {
     "description": "Only when a page is about this very thing: its id. Omit it otherwise.",
     "type": "string"
    },
    "past": {
     "description": "Only when the person wants it on a day that has already passed.",
     "type": "boolean"
    },
    "priority": {
     "description": "Only when they give it one. It shows as a flag: never write it in the text.",
     "enum": [
      "high",
      "medium",
      "low"
     ],
     "type": "string"
    },
    "reminder": {
     "description": "Reminder time on the due day, HH:mm (24-hour).",
     "type": "string"
    },
    "repeat": {
     "description": "daily, weekdays (Monday to Friday), weekly or monthly (weekly and monthly keep the due day's weekday or day of the month).",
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
  "description": "Makes a database: a table of rows with properties (a project's tasks with status and dates, a reading list, exams). With in_page it is shown inside that page (make the page first with create_page). Give its properties and, if you know them, its rows. It gets exactly the properties you list, in that order. The rows' titles are its first column, called “Name” (“Nombre” in Spanish): never list that one.",
  "name": "create_database",
  "parameters": {
   "properties": {
    "in_page": {
     "description": "Page id to show it in, at the end. Omit for a page of its own.",
     "type": "string"
    },
    "parent": {
     "description": "Without in_page: the page to put it under.",
     "type": "string"
    },
    "properties": {
     "items": {
      "properties": {
       "name": {
        "type": "string"
       },
       "options": {
        "description": "For select, multi_select and status (status: to do, in progress, done, in that order).",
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
       "title": {
        "type": "string"
       },
       "values": {
        "description": "Property name → value: text; a number; a day yyyy-MM-dd or a range yyyy-MM-dd/yyyy-MM-dd; true or false; an option's name (select, status) or a list of names (multi_select); for person, names of the people listed in that property (you can't add others: people are added from who the page is shared with).",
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
  "description": "Adds rows to a database, with their values by property name. Read it first (read_page) to see its properties and options.",
  "name": "add_rows",
  "parameters": {
   "properties": {
    "database": {
     "description": "Database id or title. Omit for the open one.",
     "type": "string"
    },
    "rows": {
     "description": "At most 100 rows.",
     "items": {
      "properties": {
       "title": {
        "type": "string"
       },
       "values": {
        "description": "Property name → value: text; a number; a day yyyy-MM-dd or a range yyyy-MM-dd/yyyy-MM-dd; true or false; an option's name (select, status) or a list of names (multi_select); for person, names of the people listed in that property (you can't add others: people are added from who the page is shared with).",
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
  "description": "Changes rows of a database: their title or values by property name. Only the values given change; null clears one.",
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
        "description": "Property name → value: text; a number; a day yyyy-MM-dd or a range yyyy-MM-dd/yyyy-MM-dd; true or false; an option's name (select, status) or a list of names (multi_select); for person, names of the people listed in that property (you can't add others: people are added from who the page is shared with).",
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
     "description": "An emoji or an icon's name: book, brain, briefcase, calendar, file-text, flag, globe, graduation-cap, heart, leaf, list-todo, star, target…",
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
  "description": "Puts a page right before or after another one, in that one's folder. To put it at the end of a folder use move_page.",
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
  "description": "Makes a document on paper, like Word's (it's saved as .docx or PDF from its menu): letters, reports, essays, résumés, contracts, minutes. For notes and study pages use create_page.",
  "name": "make_document",
  "parameters": {
   "properties": {
    "accent": {
     "description": "The headings' color, like #2F5FB3.",
     "type": "string"
    },
    "content": {
     "description": "The whole text in Markdown: #, ## and ### headings, lists, - [ ] boxes, > quotes, tables, **bold**. A line that is only [toc] lists the headings, [page] starts a new page, --- draws a rule. {center}, {right} or {caption} at the start of a line place it.",
     "type": "string"
    },
    "cover": {
     "description": "The first page goes without header, footer and number.",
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
  "description": "Changes how a document's paper is set up (only what you give), or lays an ordinary page on paper, as a document. Its words are changed with edit_block, insert_blocks and the rest, as any page's.",
  "name": "set_paper",
  "parameters": {
   "properties": {
    "accent": {
     "description": "The headings' color, like #2F5FB3.",
     "type": "string"
    },
    "cover": {
     "description": "The first page goes without header, footer and number.",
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
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    },
    "page_numbers": {
     "type": "boolean"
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
    }
   },
   "type": "object"
  }
 },
 {
  "description": "Makes a presentation, like PowerPoint's (it's saved as .pptx or PDF from its menu, and shown with Present). Vary the layouts: a title slide, then one idea per slide, few words, the detail in the notes.",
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
       "hidden": {
        "type": "boolean"
       },
       "image": {
        "description": "The image_id create_image answered with.",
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
     "description": "paper (warm, everyday), swiss (white and red, bold), night (dark), ocean (blue, business), chalk (green board, classes), clay (earthy, culture), mint (fresh, health), berry (elegant).",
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
  "description": "Changes a presentation: its slides (only the fields you give change), new ones, the order, the theme. read_page numbers its slides. The person can undo it from its card.",
  "name": "edit_slides",
  "parameters": {
   "properties": {
    "accent": {
     "description": "A color of theirs over the theme's, like #2F5FB3.",
     "type": "string"
    },
    "footer": {
     "type": "string"
    },
    "order": {
     "description": "The slides in their new order, by the number they have now.",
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
     "description": "Slides to take away, by the number they have now.",
     "items": {
      "type": "integer"
     },
     "type": "array"
    },
    "slide_numbers": {
     "type": "boolean"
    },
    "slides": {
     "items": {
      "properties": {
       "after": {
        "description": "For a new one: the slide it goes after, 0 for the start; omit for the end.",
        "type": "integer"
       },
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
       "hidden": {
        "type": "boolean"
       },
       "image": {
        "description": "The image_id create_image answered with.",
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
       "slide": {
        "description": "The number of the slide to change. Omit it for a new one.",
        "type": "integer"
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
      "type": "object"
     },
     "type": "array"
    },
    "theme": {
     "description": "paper (warm, everyday), swiss (white and red, bold), night (dark), ocean (blue, business), chalk (green board, classes), clay (earthy, culture), mint (fresh, health), berry (elegant).",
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
  "description": "Takes the person to a place of the app and leaves them there: a page or folder, Home, Projects, the calendar (in the view and day you say), the Trash, a folder that fills itself, or an agent's thread. Use it when they ask to open, show or go to something, or when what you made is best seen in its place. You don't need it to work: your cursor goes to what you read and write by itself.",
  "name": "open_place",
  "parameters": {
   "properties": {
    "day": {
     "description": "For the calendar: yyyy-MM-dd.",
     "type": "string"
    },
    "page": {
     "description": "The id of the page or folder; for smart_folder or agent, its id or name.",
     "type": "string"
    },
    "place": {
     "description": "",
     "enum": [
      "page",
      "folder",
      "home",
      "projects",
      "calendar",
      "trash",
      "smart_folder",
      "agent"
     ],
     "type": "string"
    },
    "view": {
     "description": "For the calendar: how to see it.",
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
   "required": [],
   "type": "object"
  }
 },
 {
  "description": "Presses a button of the app as their finger would, and leaves them looking at what it opens: a project's Preview, Run a code note, Export, New Task, History, Comments, Close… Give the name as it's written on it, or as they say it. Its answer says what's on screen after.",
  "name": "press_button",
  "parameters": {
   "properties": {
    "button": {
     "description": "Its name.",
     "type": "string"
    },
    "page": {
     "description": "The page or project it's on (id), to open it first when it isn't on screen.",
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
  "description": "Finds real places on the device's map: a shop, a pharmacy, a clinic, a restaurant, an address, how far something is. Around the person, or near a spot you name. It shows them in the thread on a map, with how far each one is and the way there, so don't list them again: say which you'd pick and why. It's free, exact and instant: use it and never a web search for what's near or where something is. It doesn't know prices, stock or opening hours. The first time, iOS asks the person whether the app may know where they are.",
  "name": "find_places",
  "parameters": {
   "properties": {
    "most": {
     "description": "How many, 1 to 6; 4 when omitted.",
     "type": "integer"
    },
    "near": {
     "description": "A city, postal code or address to look around. Omit it for where the person is.",
     "type": "string"
    },
    "what": {
     "description": "What to look for, as one would type it in a map: “Walmart”, “farmacia 24 horas”, “dentista”.",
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
  "description": "The city, region, postal code and country the person is in now. Only when what they've asked for depends on it and they haven't said it (the weather, local news, rents, a delivery, taxes); for places near them, find_places is enough by itself. Don't keep it with remember unless they ask.",
  "name": "where_they_are",
  "parameters": {
   "properties": {},
   "required": [],
   "type": "object"
  }
 },
 {
  "description": "Home as the person has it on this device: its widgets in order, with their ids, kinds, sizes and what each shows.",
  "name": "read_home",
  "parameters": {
   "properties": {},
   "required": [],
   "type": "object"
  }
 },
 {
  "description": "Arranges Home: adds, changes, moves or removes a widget, or starts it over from a ready-made board. The person can undo it there. Read it first with read_home. Kinds: smart (what matters now), today (to-dos), calendar, agent (an agent's card), recent, page, folder, favorites, jot (a quick note), assistant (questions to ask you), data (a figure from a spreadsheet or database: give its source, and its column and measure; the answer says the number it shows_now), progress (days in a row), countdown (to a day), habit, focus (a timer).",
  "name": "change_home",
  "parameters": {
   "properties": {
    "action": {
     "description": "",
     "enum": [
      "add",
      "change",
      "move",
      "remove",
      "start_from"
     ],
     "type": "string"
    },
    "board": {
     "description": "For start_from. It replaces every widget: only when they ask for it.",
     "enum": [
      "study",
      "work",
      "personal"
     ],
     "type": "string"
    },
    "color": {
     "description": "What it's painted with.",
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
      "night",
      "none"
     ],
     "type": "string"
    },
    "column": {
     "description": "For data: the column with the numbers. Not for count.",
     "type": "string"
    },
    "day": {
     "description": "A countdown's day, yyyy-MM-dd.",
     "type": "string"
    },
    "goal": {
     "description": "For data: what the figure is heading for.",
     "type": "number"
    },
    "kind": {
     "description": "For add.",
     "enum": [
      "smart",
      "today",
      "calendar",
      "agent",
      "recent",
      "page",
      "folder",
      "favorites",
      "jot",
      "assistant",
      "data",
      "progress",
      "countdown",
      "habit",
      "focus"
     ],
     "type": "string"
    },
    "measure": {
     "description": "For data: what to do with the column.",
     "enum": [
      "sum",
      "average",
      "count",
      "highest",
      "lowest",
      "last"
     ],
     "type": "string"
    },
    "minutes": {
     "description": "How long a focus lasts.",
     "type": "integer"
    },
    "position": {
     "description": "For add and move: its place in the order, 1 is the first.",
     "type": "integer"
    },
    "size": {
     "description": "",
     "enum": [
      "small",
      "medium",
      "large",
      "extraLarge"
     ],
     "type": "string"
    },
    "source": {
     "description": "For data: the title or id of the spreadsheet or database.",
     "type": "string"
    },
    "target": {
     "description": "The page or folder it shows (id), or the agent (id or name).",
     "type": "string"
    },
    "title": {
     "description": "A countdown's or a habit's name.",
     "type": "string"
    },
    "widget": {
     "description": "For change, move and remove: its id.",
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
  "description": "Makes a folder in Projects that fills itself with the pages that match: words, what they are, and where to look.",
  "name": "make_smart_folder",
  "parameters": {
   "properties": {
    "color": {
     "description": "",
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
      "description": "",
      "enum": [
       "tasks",
       "late",
       "favorites",
       "week",
       "checklists",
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
  "description": "Leaves a comment on a page, or answers one, in the person's name. On a shared page the others see it; the app asks the person to confirm.",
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
     "description": "The comment, in the person's voice.",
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
     "description": "",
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
     "description": "",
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
  "description": "Changes one existing block of a page: rewrites its words (a code block's code, whole), changes its type, or checks a to-do. Point at it with the id in brackets from the open page or read_page. Text with several lines becomes that block plus new blocks right after it. Defaults to the open page. The person can undo it from its card.",
  "name": "edit_block",
  "parameters": {
   "properties": {
    "block": {
     "description": "The block's id in brackets, like a3f9c.",
     "type": "string"
    },
    "checked": {
     "description": "For a to-do: done or not.",
     "type": "boolean"
    },
    "language": {
     "description": "For a code block: its language.",
     "type": "string"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    },
    "text": {
     "description": "The block's new words, whole (not only the changed part). **bold**, *italic* and ==highlight== become formatting. For a table block: the whole table in Markdown.",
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
  "description": "Inserts new blocks right after a given block, or at the top of the page. For the end of a page use add_blocks. Defaults to the open page.",
  "name": "insert_blocks",
  "parameters": {
   "properties": {
    "after": {
     "description": "The id of the block they go after, or \"top\".",
     "type": "string"
    },
    "blocks": {
     "description": "Blocks in order.",
     "items": {
      "properties": {
       "answer": {
        "description": "For toggle: the text hidden inside (for example the answer to a study question).",
        "type": "string"
       },
       "due": {
        "description": "For todo: due day, yyyy-MM-dd.",
        "type": "string"
       },
       "language": {
        "description": "For code: swift, python, javascript, json, shell… The text is then the code itself, whole, without ``` fences.",
        "type": "string"
       },
       "text": {
        "description": "One block's words, without a leading \"- \" or \"## \" (the type says that). **bold**, *italic* and ==highlight== become formatting. For table: the whole table in Markdown, one `| a | b |` line per row, the first row the header, then a `|---|---|` line.",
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
         "code"
        ],
        "type": "string"
       }
      },
      "required": [
       "type",
       "text"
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
  "description": "Removes blocks from a page: sentences, list items, headings, to-dos, photos. What is indented under a heading or toggle stays unless you list it too. Defaults to the open page. The person can undo it from its card.",
  "name": "delete_blocks",
  "parameters": {
   "properties": {
    "blocks": {
     "description": "The ids of the blocks to remove.",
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
  "description": "Moves blocks (keeping their order) to right after another block, or to the top. Use it to reorder or regroup a page. Defaults to the open page.",
  "name": "move_blocks",
  "parameters": {
   "properties": {
    "after": {
     "description": "The id of the block they go after, or \"top\".",
     "type": "string"
    },
    "blocks": {
     "description": "The ids of the blocks to move.",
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
  "description": "Replaces a word or phrase wherever it appears in a page (ignoring case and accents), keeping the rest of each block and its formatting. An empty replacement deletes the words. Good for fixing a name, a term or a repeated mistake. Defaults to the open page.",
  "name": "replace_text",
  "parameters": {
   "properties": {
    "all": {
     "description": "Every time it appears (default) or only the first.",
     "type": "boolean"
    },
    "find": {
     "description": "The exact words to find.",
     "type": "string"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    },
    "replace": {
     "description": "The words to put instead; empty to delete them.",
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
     "description": "First line to read (1-based).",
     "type": "integer"
    },
    "path": {
     "description": "The file's path in the project, like Views/ContentView.swift.",
     "type": "string"
    },
    "project": {
     "description": "Project page id; omit for this job's project or the open page's.",
     "type": "string"
    },
    "to_line": {
     "description": "Last line to read.",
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
  "description": "Writes a file of a code project, whole: creates it (with any folders its path needs) or rewrites it in place. Give the complete file, never a placeholder. A long one (over 150 lines) goes in pieces, in order: the first as usual, each next one with append true, and all but the last with more true. Returns the app's check of the code. The person can undo it from its card.",
  "name": "write_file",
  "parameters": {
   "properties": {
    "append": {
     "description": "Adds content at the end of the file instead of replacing it.",
     "type": "boolean"
    },
    "content": {
     "description": "The whole file. Markdown files become formatted blocks; code stays as written.",
     "type": "string"
    },
    "more": {
     "description": "There are more pieces of this file to come.",
     "type": "boolean"
    },
    "path": {
     "description": "The file's path, like Sources/Model.swift or README.md.",
     "type": "string"
    },
    "project": {
     "description": "Project page id; omit for this job's project or the open page's. An empty page works: write_file makes it a project.",
     "type": "string"
    }
   },
   "required": [
    "path",
    "content"
   ],
   "type": "object"
  }
 },
 {
  "description": "Opens a web page of a code project in a real browser engine on this device, runs its JavaScript for a moment and answers what happened: errors and console messages with their file and line, the page's title, how many elements it has and the start of its visible text. Call it after writing HTML, CSS or JavaScript, and fix what it reports before saying the page works. A .js file given as the path runs inside an empty page.",
  "name": "check_web",
  "parameters": {
   "properties": {
    "path": {
     "description": "The page to open, like index.html or games/snake.html; omit for index.html.",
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
  "description": "Reads the text of a PDF, a photo or an audio transcript: one attached in this chat, or one in a page (shown as [PDF: … doc id] or [image … doc id]). Long documents come in parts: read on with from. To find where a topic is in a long PDF, use find first, then read those pages whole. Read everything a task needs before writing from it.",
  "name": "read_document",
  "parameters": {
   "properties": {
    "document": {
     "description": "The doc id, or the file's name. Omit when there is only one.",
     "type": "string"
    },
    "find": {
     "description": "Words to look for: returns the pages that mention them, with excerpts.",
     "type": "string"
    },
    "from": {
     "description": "First page to read (1-based). Default 1.",
     "type": "integer"
    },
    "to": {
     "description": "Last page to read. Default: as far as fits.",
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
    "page": {
     "description": "The page id (or exact title).",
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
     "description": "Ring as an alarm instead of a notification. Needs a reminder time.",
     "type": "boolean"
    },
    "done": {
     "type": "boolean"
    },
    "due": {
     "description": "New due day, yyyy-MM-dd; an empty string removes it.",
     "type": "string"
    },
    "minutes": {
     "description": "How long it takes, 15 to 1440; 0 removes it. Needs a reminder time.",
     "type": "integer"
    },
    "page": {
     "description": "Optional page id, to tell apart to-dos with the same text.",
     "type": "string"
    },
    "past": {
     "description": "Only when the person wants it moved to a day that has already passed.",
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
     "description": "New reminder time, HH:mm; an empty string removes it.",
     "type": "string"
    },
    "repeat": {
     "description": "daily, weekdays, weekly or monthly; an empty string stops it.",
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
  "description": "Puts a picture made with create_image in a page, or across its top as the cover. Use it whenever the person wants the picture in a page; never look for a button to do it. The person can undo it from its card.",
  "name": "place_image",
  "parameters": {
   "properties": {
    "after": {
     "description": "The id of the block it goes after, or \"top\". Omit for the end of the page.",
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
    "image": {
     "description": "The image_id create_image answered with.",
     "type": "string"
    },
    "page": {
     "description": "Page id; omit for the open page.",
     "type": "string"
    }
   },
   "required": [
    "image"
   ],
   "type": "object"
  }
 },
 {
  "description": "Saves a web page into the notes as a new page: the link's card on top, then the page's own text as headings, paragraphs, lists, quotes, code and tables, faithfully. Use it when the person wants to keep, clip or save a page or an article; never retype a page with create_page. Afterwards a short summary can go at the top with insert_blocks.",
  "name": "save_link",
  "parameters": {
   "properties": {
    "parent": {
     "description": "Optional parent page id; omit for a top-level page.",
     "type": "string"
    },
    "title": {
     "description": "Optional title for the new page; the page's own title by default.",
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
  "description": "A real browser inside the app, in front of the person, for what read_link can't do: pages behind a sign in, forms, searches inside a site, shops, bookings, dashboards. To read a public article use read_link, which is quicker. Each answer brings the page in lines, and what can be used on it with a number in brackets: use that number as ref. Numbers change with the page: use the ones of the last answer. Actions: open (address; new_tab true keeps the page you're on), search (text: looks it up on the web), read (the page again, another part, or only what it says about something), press (ref, or refs for several of the same), write (ref, text, and send true to press Return after), choose (ref, option, for a choice or to check something), scroll (down or up, to load more), back, tabs (yours, with their numbers), go_tab and close_tab (tab), code (ref: the person writes in the app the code they've been sent, and it goes in that field), hand_over (why: the person does a step only they can do, and you go on after), close. Pictures come with a number too: to show the person products, places or any results, call show_results with those numbers.",
  "name": "use_browser",
  "parameters": {
   "properties": {
    "about": {
     "description": "For read: a few words; brings only the lines about it. For long pages.",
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
     "description": "For open.",
     "type": "string"
    },
    "new_tab": {
     "description": "For open: in another tab, to compare.",
     "type": "boolean"
    },
    "option": {
     "description": "For choose: the option as it's written.",
     "type": "string"
    },
    "part": {
     "description": "For read: which part of a long page.",
     "type": "integer"
    },
    "ref": {
     "description": "The number of what's used.",
     "type": "integer"
    },
    "refs": {
     "description": "For press: several of the same in one go, like every Delete of a list. Much quicker than one by one.",
     "items": {
      "type": "integer"
     },
     "type": "array"
    },
    "send": {
     "type": "boolean"
    },
    "tab": {
     "description": "For go_tab and close_tab.",
     "type": "integer"
    },
    "text": {
     "description": "For write and search.",
     "type": "string"
    },
    "up": {
     "description": "For scroll.",
     "type": "boolean"
    },
    "why": {
     "description": "For hand_over: what the person has to do, in a few words in their language.",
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
  "description": "Shows the person what was found as cards in the thread, with their pictures, prices and links: products, places, homes, recipes, articles, videos… Use it instead of a list in words. Pictures and links go by the numbers use_browser gave in this request, or with the link.",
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
        "description": "One a helper found, by its id: then nothing else is needed.",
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
        "description": "Its address, when there's no ref (from search_web or read_link). Its picture is found by itself.",
        "type": "string"
       },
       "picture": {
        "description": "The number of its picture on the page (picture 12).",
        "type": "integer"
       },
       "price": {
        "description": "As written, with its currency.",
        "type": "string"
       },
       "ref": {
        "description": "The number of its link on the page.",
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
     "description": "Optional: a few words over them.",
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
  "description": "Calls two to four helpers to work with you at the same time, each on a part of the job that needs looking on the web: compare the same thing in several shops, find flights while another finds hotels, read about several subjects. They're for this job only and aren't in the person's agents. Each browses in its own tab without the person's accounts, can't sign in, buy nor ask, and doesn't see this conversation nor the notes: give each everything it needs in its task, and nothing private. You get their reports and what they found, by card ids for show_results; you do the rest. Each costs as much as an answer: not for one thing, nor for what a single page says.",
  "name": "work_together",
  "parameters": {
   "properties": {
    "helpers": {
     "items": {
      "properties": {
       "name": {
        "description": "One or two words for what it does, in the person's language: “Vuelos”, “Hoteles”.",
        "type": "string"
       },
       "task": {
        "description": "The whole task, with every detail it needs and what to bring back, in the person's language.",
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
