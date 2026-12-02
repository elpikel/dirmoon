// Marks one menu link as current (aria-current="true"): the one the visitor
// chose (clicked, or named in the address as #pricing) until they scroll by
// themselves, and after that the one whose section is on screen. Never two at
// once. A link opts in with data-nav-section="<the section's id>". Does
// nothing on pages without such links.
export function markNavSections() {
  const links = Array.from(document.querySelectorAll("[data-nav-section]"))
    .filter(link => document.getElementById(link.dataset.navSection))
  if (links.length === 0) return

  const ids = links.map(link => link.dataset.navSection)
  const onScreen = new Set()
  const inAddress = () => ids.find(id => window.location.hash === `#${id}`) || null
  let chosen = inAddress()

  const update = () => {
    const current = chosen || ids.find(id => onScreen.has(id))
    links.forEach(link => {
      if (link.dataset.navSection === current) link.setAttribute("aria-current", "true")
      else link.removeAttribute("aria-current")
    })
  }
  const choose = id => { chosen = id; update() }

  links.forEach(link => link.addEventListener("click", () => choose(link.dataset.navSection)))
  window.addEventListener("hashchange", () => choose(inAddress()))
  ;["wheel", "touchmove", "keydown"].forEach(name =>
    window.addEventListener(name, () => { if (chosen) choose(null) }, {passive: true}))
  update()
  if (!("IntersectionObserver" in window)) return

  const observer = new IntersectionObserver(entries => {
    entries.forEach(entry => {
      if (entry.isIntersecting) onScreen.add(entry.target.id)
      else onScreen.delete(entry.target.id)
    })
    update()
  }, {rootMargin: "-35% 0px -55% 0px"})
  ids.forEach(id => observer.observe(document.getElementById(id)))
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
