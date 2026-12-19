// Navigation, dropdowns, membership dialog and copy-email button.
// Adapted from the website starter template's main.js.
const menu = document.querySelector("#navigation")
const toggle = document.querySelector(".mobile-nav-toggle")
const groups = document.querySelectorAll(".nav-group")
const closeMenu = () => {
  menu.classList.remove("open")
  toggle.setAttribute("aria-expanded", "false")
}

toggle.addEventListener("click", () => {
  toggle.setAttribute("aria-expanded", String(menu.classList.toggle("open")))
})
document.addEventListener("click", event => {
  if (!menu.contains(event.target) && !toggle.contains(event.target)) closeMenu()
  for (const group of groups) if (!group.contains(event.target)) group.open = false
})
// Close the mobile menu and any dropdown after following an in-page link.
menu.addEventListener("click", event => {
  if (event.target.closest("a")) {
    closeMenu()
    for (const group of groups) group.open = false
  }
})
document.addEventListener("keydown", event => {
  if (event.key !== "Escape") return
  const opened = [...groups].find(group => group.open)
  if (opened) {
    opened.open = false
    opened.querySelector("summary").focus()
  } else if (menu.classList.contains("open")) {
    closeMenu()
    toggle.focus()
  }
})
matchMedia("(max-width: 960px)").addEventListener("change", closeMenu)

// Membership application dialog
const dialog = document.querySelector("#joinModal")
for (const opener of document.querySelectorAll("[data-open-join]")) {
  opener.addEventListener("click", event => {
    event.preventDefault()
    closeMenu()
    dialog.showModal()
  })
}
dialog.querySelector("[data-close]").addEventListener("click", () => dialog.close())
dialog.addEventListener("click", event => { if (event.target === dialog) dialog.close() })

const copy = document.querySelector("[data-copy]")
if (copy) copy.hidden = false
copy?.addEventListener("click", async () => {
  const address = document.querySelector("#address")
  try {
    await navigator.clipboard.writeText(address.textContent)
    copy.nextElementSibling.textContent = copy.dataset.done
  } catch {
    const range = document.createRange()
    range.selectNodeContents(address)
    const selection = getSelection()
    selection.removeAllRanges()
    selection.addRange(range)
    copy.nextElementSibling.textContent = copy.dataset.manual
  }
})

document.querySelector("#yr").textContent = new Date().getFullYear()
