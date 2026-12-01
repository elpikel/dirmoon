// Sends Plausible one event, named by the page's data-scroll-event, the first
// time each element marked with data-track-section comes into view, with the
// mark as its "section" property. Does nothing on pages without them, and
// never fails when the Plausible script is absent or blocked.
export function trackSections() {
  const named = document.querySelector("[data-scroll-event]")
  const sections = document.querySelectorAll("[data-track-section]")
  if (!named || sections.length === 0 || !("IntersectionObserver" in window)) return
  const eventName = named.dataset.scrollEvent

  if (document.getElementById("plausible-script")) {
    window.plausible = window.plausible || function () { (window.plausible.q = window.plausible.q || []).push(arguments) }
  }

  const seen = new Set()
  const observer = new IntersectionObserver(entries => {
    for (const entry of entries) {
      if (!entry.isIntersecting) continue
      const section = entry.target.dataset.trackSection
      observer.unobserve(entry.target)
      if (seen.has(section)) continue
      seen.add(section)
      if (typeof window.plausible === "function") window.plausible(eventName, {props: {section}})
    }
  }, {threshold: 0.3})

  sections.forEach(section => observer.observe(section))
}
