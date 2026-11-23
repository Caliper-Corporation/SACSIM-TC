// ===========================================================================
// sacsim23_menus.rsc -- the Dashboard menu, shown while sacsim23.model is open
//
// Listed under "Menus" in ModelConfig.json. Each item runs a macro from
// src\Dashboard.rsc in the model's compiled code, with the active scenario's
// resolved parameters, through Model.Runtime.RunCode.
// ===========================================================================

MenuItem "SACSIM23 Dashboard Menu Item" text: "Dashboard"
    menu "SACSIM23 Dashboard Menu"

menu "SACSIM23 Dashboard Menu"
    MenuItem "Open Dashboard" text: "Open dashboard"
        do
        mr = CreateObject("Model.Runtime")
        mr.RunCode("Dashboard Menu Open", mr.GetValues())
        enditem

    MenuItem "Rebuild Dashboard" text: "Rebuild dashboard for this scenario"
        do
        mr = CreateObject("Model.Runtime")
        mr.RunCode("Dashboard Menu Rebuild", mr.GetValues())
        enditem
endMenu
