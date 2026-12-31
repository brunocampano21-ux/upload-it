{
 "patcher": {
  "fileversion": 1,
  "appversion": {
   "major": 8,
   "minor": 6,
   "revision": 0,
   "architecture": "x64",
   "modernui": 1
  },
  "classnamespace": "box",
  "rect": [
   60,
   60,
   900,
   620
  ],
  "bglocked": 0,
  "openinpresentation": 1,
  "default_fontsize": 10.0,
  "default_fontface": 0,
  "default_fontname": "Arial Bold",
  "gridonopen": 1,
  "gridsize": [
   8.0,
   8.0
  ],
  "gridsnaponopen": 1,
  "objectsnaponopen": 1,
  "statusbarvisible": 2,
  "toolbarvisible": 1,
  "boxanimatetime": 500,
  "enablehscroll": 1,
  "enablevscroll": 1,
  "devicewidth": 260.0,
  "description": "Upload-it: graba el máster y sube tus beats",
  "digest": "",
  "tags": "",
  "style": "",
  "subpatcher_template": "",
  "assistshowspatchername": 0,
  "boxes": [
   {
    "box": {
     "id": "bg",
     "maxclass": "panel",
     "numinlets": 1,
     "numoutlets": 0,
     "patching_rect": [
      760,
      20,
      100,
      50
     ],
     "presentation": 1,
     "presentation_rect": [
      0,
      0,
      260,
      169
     ],
     "bgcolor": [
      0.157,
      0.157,
      0.157,
      1.0
     ],
     "background": 1,
     "rounded": 0,
     "mode": 0
    }
   },
   {
    "box": {
     "id": "in",
     "maxclass": "newobj",
     "text": "plugin~",
     "numinlets": 2,
     "numoutlets": 2,
     "outlettype": [
      "signal",
      "signal"
     ],
     "patching_rect": [
      20,
      20,
      63,
      22
     ]
    }
   },
   {
    "box": {
     "id": "out",
     "maxclass": "newobj",
     "text": "plugout~",
     "numinlets": 2,
     "numoutlets": 0,
     "outlettype": [],
     "patching_rect": [
      20,
      520,
      70,
      22
     ]
    }
   },
   {
    "box": {
     "id": "rec",
     "maxclass": "newobj",
     "text": "sfrecord~ 2",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      "signal"
     ],
     "patching_rect": [
      20,
      470,
      80,
      22
     ]
    }
   },
   {
    "box": {
     "id": "title",
     "maxclass": "comment",
     "text": "Upload-it",
     "numinlets": 1,
     "numoutlets": 0,
     "patching_rect": [
      760,
      186,
      160,
      18
     ],
     "presentation": 1,
     "presentation_rect": [
      8,
      4,
      160,
      20
     ],
     "fontname": "Arial Bold",
     "fontsize": 13.0,
     "textcolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ],
     "linecount": 1
    }
   },
   {
    "box": {
     "id": "lbl",
     "maxclass": "comment",
     "text": "Nombre del beat",
     "numinlets": 1,
     "numoutlets": 0,
     "patching_rect": [
      760,
      210,
      160,
      18
     ],
     "presentation": 1,
     "presentation_rect": [
      8,
      24,
      200,
      16
     ],
     "fontname": "Arial",
     "fontsize": 10.0,
     "textcolor": [
      0.67,
      0.67,
      0.67,
      1.0
     ],
     "linecount": 1
    }
   },
   {
    "box": {
     "id": "hint",
     "maxclass": "comment",
     "text": "Ponlo el último del Máster",
     "numinlets": 1,
     "numoutlets": 0,
     "patching_rect": [
      760,
      234,
      160,
      18
     ],
     "presentation": 1,
     "presentation_rect": [
      8,
      146,
      165,
      16
     ],
     "fontname": "Arial",
     "fontsize": 9.0,
     "textcolor": [
      0.67,
      0.67,
      0.67,
      1.0
     ],
     "linecount": 1
    }
   },
   {
    "box": {
     "id": "name",
     "maxclass": "textedit",
     "numinlets": 1,
     "numoutlets": 4,
     "outlettype": [
      "",
      "int",
      "",
      ""
     ],
     "patching_rect": [
      160,
      60,
      160,
      22
     ],
     "presentation": 1,
     "presentation_rect": [
      8,
      40,
      244,
      24
     ],
     "keymode": 1,
     "lines": 1,
     "wordwrap": 0,
     "fontname": "Arial",
     "fontsize": 12.0,
     "bgcolor": [
      0.11,
      0.11,
      0.11,
      1.0
     ],
     "textcolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ],
     "bordercolor": [
      0.38,
      0.38,
      0.38,
      1.0
     ],
     "border": 1.0,
     "rounded": 4.0,
     "text": ""
    }
   },
   {
    "box": {
     "id": "pname",
     "maxclass": "newobj",
     "text": "prepend name",
     "numinlets": 1,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      160,
      100,
      98,
      22
     ]
    }
   },
   {
    "box": {
     "id": "bRec",
     "maxclass": "live.text",
     "mode": 1,
     "text": "● Grabar",
     "texton": "■ Parar",
     "numinlets": 1,
     "numoutlets": 2,
     "outlettype": [
      "",
      ""
     ],
     "parameter_enable": 0,
     "patching_rect": [
      340,
      20,
      80,
      22
     ],
     "presentation": 1,
     "presentation_rect": [
      8,
      70,
      78,
      26
     ],
     "fontname": "Arial Bold",
     "fontsize": 11.0,
     "rounded": 12.0,
     "bordercolor": [
      0,
      0,
      0,
      0
     ],
     "focusbordercolor": [
      0,
      0,
      0,
      0
     ],
     "bgcolor": [
      0.8,
      0.8,
      0.8,
      1.0
     ],
     "activebgcolor": [
      0.8,
      0.8,
      0.8,
      1.0
     ],
     "bgoncolor": [
      1.0,
      0.31,
      0.27,
      1.0
     ],
     "activebgoncolor": [
      1.0,
      0.31,
      0.27,
      1.0
     ],
     "textcolor": [
      0.06,
      0.06,
      0.06,
      1.0
     ],
     "activetextcolor": [
      0.06,
      0.06,
      0.06,
      1.0
     ],
     "textoncolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ],
     "activetextoncolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ]
    }
   },
   {
    "box": {
     "id": "bUp",
     "maxclass": "live.text",
     "mode": 0,
     "text": "Subir",
     "texton": "Subir",
     "numinlets": 1,
     "numoutlets": 2,
     "outlettype": [
      "",
      ""
     ],
     "parameter_enable": 0,
     "patching_rect": [
      460,
      20,
      80,
      22
     ],
     "presentation": 1,
     "presentation_rect": [
      91,
      70,
      78,
      26
     ],
     "fontname": "Arial Bold",
     "fontsize": 11.0,
     "rounded": 12.0,
     "bordercolor": [
      0,
      0,
      0,
      0
     ],
     "focusbordercolor": [
      0,
      0,
      0,
      0
     ],
     "bgcolor": [
      0.243,
      0.651,
      1.0,
      1.0
     ],
     "activebgcolor": [
      0.243,
      0.651,
      1.0,
      1.0
     ],
     "bgoncolor": [
      0.243,
      0.651,
      1.0,
      1.0
     ],
     "activebgoncolor": [
      0.243,
      0.651,
      1.0,
      1.0
     ],
     "textcolor": [
      0.06,
      0.06,
      0.06,
      1.0
     ],
     "activetextcolor": [
      0.06,
      0.06,
      0.06,
      1.0
     ],
     "textoncolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ],
     "activetextoncolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ]
    }
   },
   {
    "box": {
     "id": "bPanel",
     "maxclass": "live.text",
     "mode": 0,
     "text": "Panel",
     "texton": "Panel",
     "numinlets": 1,
     "numoutlets": 2,
     "outlettype": [
      "",
      ""
     ],
     "parameter_enable": 0,
     "patching_rect": [
      580,
      20,
      80,
      22
     ],
     "presentation": 1,
     "presentation_rect": [
      174,
      70,
      78,
      26
     ],
     "fontname": "Arial Bold",
     "fontsize": 11.0,
     "rounded": 12.0,
     "bordercolor": [
      0,
      0,
      0,
      0
     ],
     "focusbordercolor": [
      0,
      0,
      0,
      0
     ],
     "bgcolor": [
      0.8,
      0.8,
      0.8,
      1.0
     ],
     "activebgcolor": [
      0.8,
      0.8,
      0.8,
      1.0
     ],
     "bgoncolor": [
      0.8,
      0.8,
      0.8,
      1.0
     ],
     "activebgoncolor": [
      0.8,
      0.8,
      0.8,
      1.0
     ],
     "textcolor": [
      0.06,
      0.06,
      0.06,
      1.0
     ],
     "activetextcolor": [
      0.06,
      0.06,
      0.06,
      1.0
     ],
     "textoncolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ],
     "activetextoncolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ]
    }
   },
   {
    "box": {
     "id": "bInst",
     "maxclass": "live.text",
     "mode": 0,
     "text": "Instalar",
     "texton": "Instalar",
     "numinlets": 1,
     "numoutlets": 2,
     "outlettype": [
      "",
      ""
     ],
     "parameter_enable": 0,
     "patching_rect": [
      680,
      20,
      80,
      22
     ],
     "presentation": 1,
     "presentation_rect": [
      190,
      144,
      62,
      18
     ],
     "fontname": "Arial Bold",
     "fontsize": 9.0,
     "rounded": 12.0,
     "bordercolor": [
      0,
      0,
      0,
      0
     ],
     "focusbordercolor": [
      0,
      0,
      0,
      0
     ],
     "bgcolor": [
      0.35,
      0.35,
      0.35,
      1.0
     ],
     "activebgcolor": [
      0.35,
      0.35,
      0.35,
      1.0
     ],
     "bgoncolor": [
      0.35,
      0.35,
      0.35,
      1.0
     ],
     "activebgoncolor": [
      0.35,
      0.35,
      0.35,
      1.0
     ],
     "textcolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ],
     "activetextcolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ],
     "textoncolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ],
     "activetextoncolor": [
      0.95,
      0.95,
      0.95,
      1.0
     ]
    }
   },
   {
    "box": {
     "id": "selr",
     "maxclass": "newobj",
     "text": "sel 1 0",
     "numinlets": 3,
     "numoutlets": 3,
     "outlettype": [
      "",
      "",
      ""
     ],
     "patching_rect": [
      340,
      60,
      63,
      22
     ]
    }
   },
   {
    "box": {
     "id": "tr1",
     "maxclass": "newobj",
     "text": "t b b",
     "numinlets": 1,
     "numoutlets": 2,
     "outlettype": [
      "bang",
      "bang"
     ],
     "patching_rect": [
      340,
      100,
      49,
      22
     ]
    }
   },
   {
    "box": {
     "id": "mrs",
     "maxclass": "message",
     "text": "recstart",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      340,
      140,
      70,
      22
     ]
    }
   },
   {
    "box": {
     "id": "tr0",
     "maxclass": "newobj",
     "text": "t b b",
     "numinlets": 1,
     "numoutlets": 2,
     "outlettype": [
      "bang",
      "bang"
     ],
     "patching_rect": [
      420,
      100,
      49,
      22
     ]
    }
   },
   {
    "box": {
     "id": "m0",
     "maxclass": "message",
     "text": "0",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      460,
      140,
      40,
      22
     ]
    }
   },
   {
    "box": {
     "id": "dly",
     "maxclass": "newobj",
     "text": "delay 300",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      "bang"
     ],
     "patching_rect": [
      400,
      170,
      77,
      22
     ]
    }
   },
   {
    "box": {
     "id": "mst",
     "maxclass": "message",
     "text": "recstop",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      400,
      200,
      63,
      22
     ]
    }
   },
   {
    "box": {
     "id": "tu",
     "maxclass": "newobj",
     "text": "t b",
     "numinlets": 1,
     "numoutlets": 1,
     "outlettype": [
      "bang"
     ],
     "patching_rect": [
      460,
      60,
      40,
      22
     ]
    }
   },
   {
    "box": {
     "id": "su",
     "maxclass": "newobj",
     "text": "speedlim 3000",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      460,
      230,
      105,
      22
     ]
    }
   },
   {
    "box": {
     "id": "tu2",
     "maxclass": "newobj",
     "text": "t b b",
     "numinlets": 1,
     "numoutlets": 2,
     "outlettype": [
      "bang",
      "bang"
     ],
     "patching_rect": [
      460,
      260,
      49,
      22
     ]
    }
   },
   {
    "box": {
     "id": "mup",
     "maxclass": "message",
     "text": "subir",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      460,
      290,
      49,
      22
     ]
    }
   },
   {
    "box": {
     "id": "tp",
     "maxclass": "newobj",
     "text": "t b",
     "numinlets": 1,
     "numoutlets": 1,
     "outlettype": [
      "bang"
     ],
     "patching_rect": [
      580,
      60,
      40,
      22
     ]
    }
   },
   {
    "box": {
     "id": "sp",
     "maxclass": "newobj",
     "text": "speedlim 2000",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      580,
      100,
      105,
      22
     ]
    }
   },
   {
    "box": {
     "id": "mp",
     "maxclass": "message",
     "text": "panel",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      580,
      140,
      49,
      22
     ]
    }
   },
   {
    "box": {
     "id": "ti",
     "maxclass": "newobj",
     "text": "t b",
     "numinlets": 1,
     "numoutlets": 1,
     "outlettype": [
      "bang"
     ],
     "patching_rect": [
      680,
      60,
      40,
      22
     ]
    }
   },
   {
    "box": {
     "id": "si",
     "maxclass": "newobj",
     "text": "speedlim 5000",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      680,
      100,
      105,
      22
     ]
    }
   },
   {
    "box": {
     "id": "mi",
     "maxclass": "message",
     "text": "script npm install",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      680,
      140,
      140,
      22
     ]
    }
   },
   {
    "box": {
     "id": "node",
     "maxclass": "newobj",
     "text": "node.script server.js @autostart 1 @watch 0",
     "numinlets": 1,
     "numoutlets": 2,
     "outlettype": [
      "",
      ""
     ],
     "patching_rect": [
      160,
      330,
      280,
      22
     ],
     "saved_object_attributes": {
      "autostart": 1,
      "defer": 0,
      "watch": 0
     }
    }
   },
   {
    "box": {
     "id": "route",
     "maxclass": "newobj",
     "text": "route status name recopen recgo recbutton",
     "numinlets": 1,
     "numoutlets": 6,
     "outlettype": [
      "",
      "",
      "",
      "",
      "",
      ""
     ],
     "patching_rect": [
      160,
      370,
      280,
      22
     ]
    }
   },
   {
    "box": {
     "id": "ps1",
     "maxclass": "newobj",
     "text": "prepend set",
     "numinlets": 1,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      160,
      410,
      91,
      22
     ]
    }
   },
   {
    "box": {
     "id": "status",
     "maxclass": "comment",
     "text": "Iniciando…",
     "numinlets": 1,
     "numoutlets": 0,
     "patching_rect": [
      160,
      440,
      220,
      18
     ],
     "presentation": 1,
     "presentation_rect": [
      8,
      102,
      244,
      40
     ],
     "fontname": "Arial",
     "fontsize": 11.0,
     "linecount": 2,
     "textcolor": [
      0.67,
      0.67,
      0.67,
      1.0
     ]
    }
   },
   {
    "box": {
     "id": "ps2",
     "maxclass": "newobj",
     "text": "prepend set",
     "numinlets": 1,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      250,
      410,
      91,
      22
     ]
    }
   },
   {
    "box": {
     "id": "po",
     "maxclass": "newobj",
     "text": "prepend open",
     "numinlets": 1,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      120,
      410,
      98,
      22
     ]
    }
   },
   {
    "box": {
     "id": "ps3",
     "maxclass": "newobj",
     "text": "prepend set",
     "numinlets": 1,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      340,
      410,
      91,
      22
     ]
    }
   },
   {
    "box": {
     "id": "lb",
     "maxclass": "newobj",
     "text": "loadbang",
     "numinlets": 1,
     "numoutlets": 1,
     "outlettype": [
      "bang"
     ],
     "patching_rect": [
      600,
      330,
      70,
      22
     ]
    }
   },
   {
    "box": {
     "id": "dl2",
     "maxclass": "newobj",
     "text": "delay 1500",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      "bang"
     ],
     "patching_rect": [
      600,
      360,
      84,
      22
     ]
    }
   },
   {
    "box": {
     "id": "mss",
     "maxclass": "message",
     "text": "script start",
     "numinlets": 2,
     "numoutlets": 1,
     "outlettype": [
      ""
     ],
     "patching_rect": [
      600,
      390,
      98,
      22
     ]
    }
   },
   {
    "box": {
     "id": "info",
     "maxclass": "comment",
     "text": "Upload-it: el audio pasa intacto. server.js y la carpeta panel deben estar junto a este dispositivo.",
     "numinlets": 1,
     "numoutlets": 0,
     "patching_rect": [
      20,
      560,
      600,
      18
     ]
    }
   }
  ],
  "lines": [
   {
    "patchline": {
     "source": [
      "in",
      0
     ],
     "destination": [
      "out",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "in",
      1
     ],
     "destination": [
      "out",
      1
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "in",
      0
     ],
     "destination": [
      "rec",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "in",
      1
     ],
     "destination": [
      "rec",
      1
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "name",
      0
     ],
     "destination": [
      "pname",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "bRec",
      0
     ],
     "destination": [
      "selr",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "selr",
      0
     ],
     "destination": [
      "tr1",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "tr1",
      1
     ],
     "destination": [
      "name",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "tr1",
      0
     ],
     "destination": [
      "mrs",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "selr",
      1
     ],
     "destination": [
      "tr0",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "tr0",
      1
     ],
     "destination": [
      "m0",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "m0",
      0
     ],
     "destination": [
      "rec",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "tr0",
      0
     ],
     "destination": [
      "dly",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "dly",
      0
     ],
     "destination": [
      "mst",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "bUp",
      0
     ],
     "destination": [
      "tu",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "tu",
      0
     ],
     "destination": [
      "su",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "su",
      0
     ],
     "destination": [
      "tu2",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "tu2",
      1
     ],
     "destination": [
      "name",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "tu2",
      0
     ],
     "destination": [
      "mup",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "bPanel",
      0
     ],
     "destination": [
      "tp",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "tp",
      0
     ],
     "destination": [
      "sp",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "sp",
      0
     ],
     "destination": [
      "mp",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "bInst",
      0
     ],
     "destination": [
      "ti",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "ti",
      0
     ],
     "destination": [
      "si",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "si",
      0
     ],
     "destination": [
      "mi",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "pname",
      0
     ],
     "destination": [
      "node",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "mrs",
      0
     ],
     "destination": [
      "node",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "mst",
      0
     ],
     "destination": [
      "node",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "mup",
      0
     ],
     "destination": [
      "node",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "mp",
      0
     ],
     "destination": [
      "node",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "mi",
      0
     ],
     "destination": [
      "node",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "node",
      0
     ],
     "destination": [
      "route",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "route",
      0
     ],
     "destination": [
      "ps1",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "ps1",
      0
     ],
     "destination": [
      "status",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "route",
      1
     ],
     "destination": [
      "ps2",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "ps2",
      0
     ],
     "destination": [
      "name",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "route",
      2
     ],
     "destination": [
      "po",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "po",
      0
     ],
     "destination": [
      "rec",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "route",
      3
     ],
     "destination": [
      "rec",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "route",
      4
     ],
     "destination": [
      "ps3",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "ps3",
      0
     ],
     "destination": [
      "bRec",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "lb",
      0
     ],
     "destination": [
      "dl2",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "dl2",
      0
     ],
     "destination": [
      "mss",
      0
     ]
    }
   },
   {
    "patchline": {
     "source": [
      "mss",
      0
     ],
     "destination": [
      "node",
      0
     ]
    }
   }
  ],
  "dependency_cache": [
   {
    "name": "server.js",
    "bootpath": ".",
    "type": "TEXT",
    "implicit": 1
   }
  ],
  "latency": 0,
  "is_mpe": 0,
  "external_mpe_tuning_enabled": 0,
  "minimum_live_version": "",
  "minimum_max_version": "",
  "platform_compatibility": 0,
  "autosave": 0
 }
}