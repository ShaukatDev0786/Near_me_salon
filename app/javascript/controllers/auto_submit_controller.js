import { Controller } from "@hotwired/stimulus"

// Put on a <form>; call auto-submit#submit from a field's change event.
export default class extends Controller {
  submit() {
    this.element.requestSubmit()
  }
}
