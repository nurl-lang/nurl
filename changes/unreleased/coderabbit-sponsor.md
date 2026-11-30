### Added

- **"Sponsored by CodeRabbit" on the homepage, playground and registry.**
  NURL development is sponsored by [CodeRabbit](https://www.coderabbit.ai).
  The homepage shows the logo under the contributors in the hero and in a
  new Sponsors section, and its Markdown twin (`/index.md`) names the
  sponsor. The playground shows a small badge at the right end of the
  toolbar. Registry pages show it in the header (hidden on narrow screens)
  and in the footer. The worker serves the logos itself from
  `/sponsors/*.svg`. All three use CodeRabbit's official logo files,
  unmodified. The homepage and the registry switch between the
  light-background and dark-background logo with the colour scheme; the
  playground has only a dark theme and always shows the white logo.
