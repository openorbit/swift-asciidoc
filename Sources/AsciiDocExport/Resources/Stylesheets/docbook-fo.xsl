<?xml version="1.0" encoding="UTF-8"?>
<!-- Copyright (c) 2026 Mattias Holm; SPDX-License-Identifier: Apache-2.0 -->
<!-- Package customization; upstream stylesheets remain unchanged. -->
<xsl:stylesheet xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
                xmlns:d="http://docbook.org/ns/docbook"
                xmlns:fo="http://www.w3.org/1999/XSL/Format" version="1.0">
  <xsl:import href="docbook-xsl-ns-1.79.2/fo/docbook.xsl"/>
  <xsl:template match="d:emphasis[@role='light' or @role='oblique' or @role='italic' or @role='normal' or @role='normal-weight' or @role='smallcaps' or @role='normal-variant' or @role='underline']">
    <fo:inline>
      <xsl:choose>
        <xsl:when test="@role='light'"><xsl:attribute name="font-weight">300</xsl:attribute></xsl:when>
        <xsl:when test="@role='oblique'"><xsl:attribute name="font-style">oblique</xsl:attribute></xsl:when>
        <xsl:when test="@role='italic'"><xsl:attribute name="font-style">italic</xsl:attribute></xsl:when>
        <xsl:when test="@role='normal'"><xsl:attribute name="font-style">normal</xsl:attribute></xsl:when>
        <xsl:when test="@role='normal-weight'"><xsl:attribute name="font-weight">normal</xsl:attribute></xsl:when>
        <xsl:when test="@role='smallcaps'"><xsl:attribute name="font-variant">small-caps</xsl:attribute></xsl:when>
        <xsl:when test="@role='normal-variant'"><xsl:attribute name="font-variant">normal</xsl:attribute></xsl:when>
        <xsl:when test="@role='underline'"><xsl:attribute name="text-decoration">underline</xsl:attribute></xsl:when>
      </xsl:choose>
      <xsl:apply-templates/>
    </fo:inline>
  </xsl:template>
  <xsl:template match="d:bibliomixed[@role='csl-indent']">
    <fo:block start-indent="2em" text-indent="0pt">
      <xsl:attribute name="id"><xsl:call-template name="object.id"/></xsl:attribute>
      <xsl:apply-templates mode="bibliomixed.mode"/>
    </fo:block>
  </xsl:template>
  <xsl:template match="d:bibliomixed[@role='csl-margin']">
    <fo:block-container start-indent="0pt" text-indent="0pt">
      <xsl:attribute name="id"><xsl:call-template name="object.id"/></xsl:attribute>
      <fo:block-container absolute-position="absolute" top="0pt"
                          left="0pt - ({normalize-space($page.margin.inner)})"
                          width="{$page.margin.inner}">
        <fo:block wrap-option="no-wrap" text-align="end">
          <xsl:apply-templates select="d:phrase[@role='csl-label']/node()"/>
          <fo:leader leader-pattern="space" leader-length="0.75em"/>
        </fo:block>
      </fo:block-container>
      <fo:block><xsl:apply-templates select="d:phrase[@role='csl-body']/node()"/></fo:block>
    </fo:block-container>
  </xsl:template>
</xsl:stylesheet>
