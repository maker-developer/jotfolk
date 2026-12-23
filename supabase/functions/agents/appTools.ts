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
 }
];
