// Marks a menu link as current (aria-current="true") while the section it
// leads to is on screen, and at once when the link is clicked. A link opts in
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

    link.addEventListener("click", () => mark(link, true))
    if (window.location.hash === `#${section.id}`) mark(link, true)
    if (!("IntersectionObserver" in window)) return

    new IntersectionObserver(entries => {
      entries.forEach(entry => mark(link, entry.isIntersecting))
    }, {rootMargin: "-35% 0px -55% 0px"}).observe(section)
  })
}
