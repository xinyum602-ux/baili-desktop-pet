import AppKit

let app = NSApplication.shared
let controller = PetController()
app.delegate = controller
app.run()
