<?xml version="1.0" encoding="UTF-8"?>
<!-- Package customization; upstream stylesheets remain unchanged. -->
<xsl:stylesheet xmlns:xsl="http://www.w3.org/1999/XSL/Transform" xmlns:d="http://docbook.org/ns/docbook" xmlns="http://www.w3.org/1999/xhtml" exclude-result-prefixes="d" version="3.0">
  <xsl:import href="docbook-xsltng-2.7.1/xslt/docbook.xsl"/>
  <xsl:param name="resource-base-uri" select="'asciidoc-xsltng-2.7.1/'"/>
  <xsl:template match="d:emphasis[@role=('italic','normal','normal-weight','smallcaps','normal-variant')]">
    <span>
      <xsl:attribute name="style" select="if (@role='italic') then 'font-style:italic;'
        else if (@role='normal') then 'font-style:normal;'
        else if (@role='normal-weight') then 'font-weight:normal;'
        else if (@role='smallcaps') then 'font-variant:small-caps;' else 'font-variant:normal;'"/>
      <xsl:apply-templates/>
    </span>
  </xsl:template>
</xsl:stylesheet>
