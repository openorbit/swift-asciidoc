<?xml version="1.0" encoding="UTF-8"?>
<!-- Package customization; upstream stylesheets remain unchanged. -->
<xsl:stylesheet xmlns:xsl="http://www.w3.org/1999/XSL/Transform" xmlns:d="http://docbook.org/ns/docbook" xmlns:m="http://docbook.org/ns/docbook/modes" xmlns="http://www.w3.org/1999/xhtml" exclude-result-prefixes="d m" version="3.0">
  <xsl:import href="docbook-xsltng-2.7.1/xslt/docbook.xsl"/>
  <xsl:param name="resource-base-uri" select="'asciidoc-xsltng-2.7.1/'"/>
  <xsl:template match="d:emphasis[@role=('light','oblique','italic','normal','normal-weight','smallcaps','normal-variant','underline')]" mode="m:docbook">
    <span>
      <xsl:attribute name="style" select="if (@role='light') then 'font-weight:300;' else if (@role='oblique') then 'font-style:oblique;' else if (@role='italic') then 'font-style:italic;'
        else if (@role='normal') then 'font-style:normal;'
        else if (@role='normal-weight') then 'font-weight:normal;'
        else if (@role='smallcaps') then 'font-variant:small-caps;' else if (@role='underline') then 'text-decoration:underline;' else 'font-variant:normal;'"/>
      <xsl:apply-templates mode="#current"/>
    </span>
  </xsl:template>
  <xsl:template match="d:bibliomixed[@role='csl-indent']" mode="m:docbook">
    <div class="csl-indent" style="margin-left:2em"><xsl:next-match/></div>
  </xsl:template>
  <xsl:template match="d:bibliomixed[@role='csl-margin']" mode="m:docbook">
    <div class="csl-margin-row" style="position:relative">
      <xsl:if test="@xml:id"><xsl:attribute name="id" select="@xml:id"/></xsl:if>
      <span class="csl-left-margin" style="position:absolute;right:calc(100% + .75em);white-space:nowrap">
        <xsl:apply-templates select="d:phrase[@role='csl-label']/node()" mode="m:docbook"/>
      </span>
      <div class="csl-right-inline"><xsl:apply-templates select="d:phrase[@role='csl-body']/node()" mode="m:docbook"/></div>
    </div>
  </xsl:template>
</xsl:stylesheet>
