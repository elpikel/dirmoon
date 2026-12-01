// Marks a menu link as current (aria-current="true") while the section it
// leads to is on screen or is the one in the address (#pricing), and at once
// when the link is clicked. A link opts in
// with data-nav-section="<the section's id>". Does nothing on pages without
// such links.
export function markNavSections() {
  const links = Array.from(document.querySelectorAll("[data-nav-section]"))
  if (links.length === 0) return

  const mark = (link, current) => {
    if (current) link.setAttribute("aria-current", "true")
    else link.removeAttribute("aria-current")
  }

  links.forEach(link => {
    const section = document.getElementById(link.dataset.navSection)
    if (!section) return

    const chosen = () => window.location.hash === `#${section.id}`
    let onScreen = false
    const update = () => mark(link, onScreen || chosen())

    link.addEventListener("click", () => mark(link, true))
    window.addEventListener("hashchange", update)
    update()
    if (!("IntersectionObserver" in window)) return

    new IntersectionObserver(entries => {
      entries.forEach(entry => { onScreen = entry.isIntersecting })
      update()
    }, {rootMargin: "-35% 0px -55% 0px"}).observe(section)
  })
}


// On a narrow screen the menu opens from a checkbox (no script needed). After
// a link inside it is chosen, close it again, so a link to a section of the
// same page doesn't leave the menu covering that section.
export function closeMenuOnChoice() {
  document.querySelectorAll("[data-part=menu-toggle]").forEach(toggle => {
    const nav = toggle.parentElement.querySelector("nav")
    if (nav) nav.addEventListener("click", event => { if (event.target.closest("a")) toggle.checked = false })
  })
}
