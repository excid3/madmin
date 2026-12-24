import { Controller } from "@hotwired/stimulus"

// Adds and removes index filter rows. When the column changes, the row gets
// that column's operators and value field from the server-rendered markup
export default class extends Controller {
  static targets = ["rows", "row", "operators", "value"]

  add() {
    this.rowsTarget.append(this.rowTarget.content.cloneNode(true))
    this.rowsTarget.lastElementChild.querySelector("select").focus()
  }

  remove(event) {
    event.target.closest("[data-filter-row]").remove()
  }

  changeColumn(event) {
    const row = event.target.closest("[data-filter-row]")
    const column = event.target.selectedOptions[0]
    const operator = row.querySelector("[name='filters[][operator]']")
    const operators = this.operatorsTargets.find(template => template.dataset.filterType == column.dataset.filterType)
    const value = this.valueTargets.find(template => template.dataset.column == column.value)

    operator.replaceChildren(operators.content.cloneNode(true))
    row.querySelector("[data-filter-value]").replaceChildren(value.content.cloneNode(true))
    this.changeOperator({ target: operator })
  }

  changeOperator(event) {
    const row = event.target.closest("[data-filter-row]")
    row.querySelector("[data-filter-value]").hidden = "withoutValue" in event.target.selectedOptions[0].dataset
  }
}
