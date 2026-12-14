"""
UI settings for the demo app.

>>> EDIT THIS FILE, commit and push to `main` to demo the GitOps pipeline. <<<

GitHub Actions will test + build a new image, push it to DockerHub, update the
image tag in helm/webapp/values.yaml, and ArgoCD will roll the new version out.
Refresh the page (or watch the live "served by" panel) and the UI changes.
"""

UI = {
    "headline": "GitOps Demo: Version 1",
    "subtitle": "Built by GitHub Actions, shipped by ArgoCD, running on self-managed Kubernetes.",
    "theme_color": "#2563eb",  # try "#16a34a" (green) or "#dc2626" (red)
    "emoji": "🚀",
}
