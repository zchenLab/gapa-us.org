function unwrapAtlasRing(ring) {
  let offset = 0
  let previousLongitude = Number(ring[0]?.[0] || 0)
  return ring.map(([rawLongitude, latitude], index) => {
    let longitude = Number(rawLongitude) + offset
    if (index) {
      const change = longitude - previousLongitude
      if (change > 180) {
        offset -= 360
        longitude -= 360
      } else if (change < -180) {
        offset += 360
        longitude += 360
      }
    }
    previousLongitude = longitude
    return [longitude, Number(latitude)]
  })
}

function paintAtlasPolygons(context, polygons, width, height, { fill, stroke, lineWidth = 1 } = {}) {
  for (const polygon of polygons) {
    const rings = polygon.map(unwrapAtlasRing)
    for (const horizontalShift of [-width, 0, width]) {
      context.beginPath()
      for (const ring of rings) {
        ring.forEach(([longitude, latitude], index) => {
          const x = (longitude + 180) / 360 * width + horizontalShift
          const y = (90 - latitude) / 180 * height
          if (!index) context.moveTo(x, y)
          else context.lineTo(x, y)
        })
        context.closePath()
      }
      if (fill) {
        context.fillStyle = fill
        context.fill("evenodd")
      }
      if (stroke) {
        context.strokeStyle = stroke
        context.lineWidth = lineWidth
        context.stroke()
      }
    }
  }
}

function createAtlasCountryRaster(countries, counts) {
  const width = 1024
  const height = 512
  const createSurface = () => {
    const canvas = document.createElement("canvas")
    canvas.width = width
    canvas.height = height
    return { canvas, context: canvas.getContext("2d", { willReadFrequently: true }) }
  }
  const land = createSurface()
  const regions = createSurface()
  const borders = createSurface()
  const countryIds = createSurface()
  const countriesById = []
  const accent = getComputedStyle(document.documentElement).getPropertyValue("--red").trim()
  const rgb = accent.slice(1).match(/../g).map(hex => parseInt(hex, 16))
  const maximum = Math.max(1, ...counts.values())

  for (const country of countries) {
    countriesById[country.id] = country
    paintAtlasPolygons(land.context, country.polygons, width, height, { fill: "#fff" })
    paintAtlasPolygons(borders.context, country.polygons, width, height, { stroke: "#fff", lineWidth: 0.8 })
    const count = counts.get(country.iso)
    if (count) {
      const strength = 0.34 + 0.66 * Math.sqrt(count / maximum)
      const color = rgb.map(c => Math.round(255 - (255 - c) * strength))
      paintAtlasPolygons(regions.context, country.polygons, width, height, { fill: `rgb(${color.join(',')})` })
    }
    const red = country.id & 255
    const green = (country.id >> 8) & 255
    const blue = (country.id >> 16) & 255
    paintAtlasPolygons(countryIds.context, country.polygons, width, height, { fill: `rgb(${red}, ${green}, ${blue})` })
  }

  return {
    width,
    height,
    countriesById,
    landPixels: land.context.getImageData(0, 0, width, height).data,
    regionPixels: regions.context.getImageData(0, 0, width, height).data,
    borderPixels: borders.context.getImageData(0, 0, width, height).data,
    countryIdPixels: countryIds.context.getImageData(0, 0, width, height).data,
  }
}

function createAtlasCountryTexture(raster, axisTilt) {
  const resolution = 360
  const canvas = document.createElement("canvas")
  canvas.width = resolution
  canvas.height = resolution
  const context = canvas.getContext("2d")
  const image = context.createImageData(resolution, resolution)
  const pointCount = resolution * resolution
  const horizontal = new Float32Array(pointCount)
  const vertical = new Float32Array(pointCount)
  const depth = new Float32Array(pointCount)
  const inside = []
  depth.fill(-1)

  for (let y = 0; y < resolution; y += 1) {
    for (let x = 0; x < resolution; x += 1) {
      const index = y * resolution + x
      const localX = (x + 0.5 - resolution / 2) / (resolution / 2)
      const localY = (resolution / 2 - y - 0.5) / (resolution / 2)
      const squaredDistance = localX * localX + localY * localY
      if (squaredDistance > 1) continue
      horizontal[index] = localX
      vertical[index] = localY
      depth[index] = Math.sqrt(1 - squaredDistance)
      inside.push(index)
    }
  }

  const insideIndexes = Uint32Array.from(inside)
  const sourceLongitudes = new Float32Array(pointCount)
  const sourceRows = new Uint32Array(pointCount)
  const axisCosine = Math.cos(axisTilt)
  const axisSine = Math.sin(axisTilt)
  const fullTurn = Math.PI * 2
  let mappedLatitudeRotation = Number.NaN

  const mapLatitude = (latitudeRotation) => {
    const tiltCosine = Math.cos(latitudeRotation)
    const tiltSine = Math.sin(latitudeRotation)
    for (let position = 0; position < insideIndexes.length; position += 1) {
      const index = insideIndexes[position]
      const screenX = horizontal[index]
      const screenY = vertical[index]
      const localDepth = depth[index]
      const localX = screenX * axisCosine + screenY * axisSine
      const localY = -screenX * axisSine + screenY * axisCosine
      const latitudeAxis = localY * tiltCosine + localDepth * tiltSine
      const longitudeDepth = -localY * tiltSine + localDepth * tiltCosine
      const longitude = Math.atan2(localX, longitudeDepth)
      const latitude = Math.asin(Math.max(-1, Math.min(1, latitudeAxis)))
      sourceLongitudes[index] = (longitude + Math.PI) / fullTurn * raster.width
      const sourceY = Math.min(raster.height - 1, Math.max(0, Math.floor((Math.PI / 2 - latitude) / Math.PI * raster.height)))
      sourceRows[index] = sourceY * raster.width * 4
    }
    mappedLatitudeRotation = latitudeRotation
  }

  const render = (longitudeRotation, latitudeRotation) => {
    if (!Number.isFinite(mappedLatitudeRotation) || Math.abs(mappedLatitudeRotation - latitudeRotation) > 0.00025) {
      mapLatitude(latitudeRotation)
    }
    const pixels = image.data
    pixels.fill(0)
    let rotationPixels = longitudeRotation / fullTurn * raster.width % raster.width
    if (rotationPixels < 0) rotationPixels += raster.width
    for (let position = 0; position < insideIndexes.length; position += 1) {
      const index = insideIndexes[position]
      const localDepth = depth[index]
      let sourceX = Math.floor(sourceLongitudes[index] - rotationPixels)
      if (sourceX < 0) sourceX += raster.width
      else if (sourceX >= raster.width) sourceX -= raster.width
      const sourceOffset = sourceRows[index] + sourceX * 4
      const landAlpha = raster.landPixels[sourceOffset + 3]
      const regionAlpha = raster.regionPixels[sourceOffset + 3]
      const borderAlpha = raster.borderPixels[sourceOffset + 3]
      if (!landAlpha && !borderAlpha) continue
      const output = index * 4
      if (regionAlpha) {
        const shade = 0.9 + localDepth * 0.1
        pixels[output] = Math.round(raster.regionPixels[sourceOffset] * shade)
        pixels[output + 1] = Math.round(raster.regionPixels[sourceOffset + 1] * shade)
        pixels[output + 2] = Math.round(raster.regionPixels[sourceOffset + 2] * shade)
        pixels[output + 3] = Math.round(regionAlpha / 255 * (200 + localDepth * 35))
      } else {
        pixels[output] = Math.round(126 + localDepth * 18)
        pixels[output + 1] = Math.round(111 + localDepth * 17)
        pixels[output + 2] = Math.round(98 + localDepth * 15)
        pixels[output + 3] = Math.round(landAlpha / 255 * (33 + localDepth * 24))
      }
      if (borderAlpha) {
        const borderStrength = borderAlpha / 255
        pixels[output] = Math.round(pixels[output] * (1 - borderStrength * 0.34) + 74 * borderStrength * 0.34)
        pixels[output + 1] = Math.round(pixels[output + 1] * (1 - borderStrength * 0.34) + 57 * borderStrength * 0.34)
        pixels[output + 2] = Math.round(pixels[output + 2] * (1 - borderStrength * 0.34) + 48 * borderStrength * 0.34)
        pixels[output + 3] = Math.max(pixels[output + 3], Math.round(borderStrength * 112))
      }
    }
    context.putImageData(image, 0, 0)
    return canvas
  }

  return { render }
}

async function initGlobe() {
  const canvas = document.querySelector("#globe-canvas")
  const context = canvas.getContext("2d")
  if (!context) return
  const tooltip = canvas.parentElement.querySelector(".globe__tooltip")
  const countries = await (await fetch("assets/world.json")).json()
  const counts = new Map(Object.entries(JSON.parse(canvas.dataset.counts)))
  const axisTilt = -0.18
  const countryRaster = countries.length ? createAtlasCountryRaster(countries, counts) : null
  const countryTexture = countryRaster ? createAtlasCountryTexture(countryRaster, axisTilt) : null
  const motion = !window.matchMedia("(prefers-reduced-motion: reduce)").matches
  const compactGlobe = window.matchMedia("(max-width: 720px)").matches
  const autoRotationSpeed = compactGlobe ? 0.000012 : 0.000018
  let size = 0
  let ratio = 1
  let longitudeRotation = -1.58
  let latitudeRotation = -0.12
  let dragging = false
  let dragOrigin = null
  let dragVelocity = 0
  let lastFrame = 0
  let countrySurface = null
  let hoverPoint = null
  let resizeObserver

  const clamp = (value, minimum, maximum) => Math.min(maximum, Math.max(minimum, value))
  const axisCosine = Math.cos(axisTilt)
  const axisSine = Math.sin(axisTilt)

  const resize = () => {
    size = Math.max(260, Math.round(canvas.getBoundingClientRect().width || 360))
    ratio = Math.min(window.devicePixelRatio || 1, 2)
    canvas.width = Math.round(size * ratio)
    canvas.height = Math.round(size * ratio)
    context.setTransform(ratio, 0, 0, ratio, 0, 0)
    draw(performance.now())
  }

  const project = (longitude, latitude, radius, center) => {
    const lambda = longitude * Math.PI / 180 + longitudeRotation
    const phi = latitude * Math.PI / 180
    const cosPhi = Math.cos(phi)
    const x = cosPhi * Math.sin(lambda)
    const vertical = Math.sin(phi)
    const depth = cosPhi * Math.cos(lambda)
    const tiltCosine = Math.cos(latitudeRotation)
    const tiltSine = Math.sin(latitudeRotation)
    const y = vertical * tiltCosine - depth * tiltSine
    const z = vertical * tiltSine + depth * tiltCosine
    const projectedX = x * axisCosine - y * axisSine
    const projectedY = x * axisSine + y * axisCosine
    return {
      x: center + radius * projectedX,
      y: center - radius * projectedY,
      z,
    }
  }

  const strokePath = (points, radius, center, color, width = 1) => {
    context.beginPath()
    let drawing = false
    for (const [longitude, latitude] of points) {
      const point = project(longitude, latitude, radius, center)
      if (point.z <= 0.006) {
        drawing = false
        continue
      }
      if (!drawing) context.moveTo(point.x, point.y)
      else context.lineTo(point.x, point.y)
      drawing = true
    }
    context.strokeStyle = color
    context.lineWidth = width
    context.stroke()
  }

  const hideTooltip = () => {
    if (!tooltip) return
    tooltip.hidden = true
    tooltip.textContent = ""
  }

  const countryAtPoint = (x, y, radius, center) => {
    if (!countryRaster) return null
    const screenX = (x - center) / radius
    const screenY = (center - y) / radius
    const squaredDistance = screenX * screenX + screenY * screenY
    if (squaredDistance > 1) return null
    const localDepth = Math.sqrt(1 - squaredDistance)
    const localX = screenX * axisCosine + screenY * axisSine
    const localY = -screenX * axisSine + screenY * axisCosine
    const tiltCosine = Math.cos(latitudeRotation)
    const tiltSine = Math.sin(latitudeRotation)
    const latitudeAxis = localY * tiltCosine + localDepth * tiltSine
    const longitudeDepth = -localY * tiltSine + localDepth * tiltCosine
    let longitude = Math.atan2(localX, longitudeDepth) - longitudeRotation
    longitude = ((longitude + Math.PI) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2) - Math.PI
    const latitude = Math.asin(clamp(latitudeAxis, -1, 1))
    const sourceX = Math.min(countryRaster.width - 1, Math.floor((longitude + Math.PI) / (Math.PI * 2) * countryRaster.width))
    const sourceY = Math.min(countryRaster.height - 1, Math.max(0, Math.floor((Math.PI / 2 - latitude) / Math.PI * countryRaster.height)))
    const sourceOffset = (sourceY * countryRaster.width + sourceX) * 4
    if (countryRaster.countryIdPixels[sourceOffset + 3] < 32) return null
    const countryId = countryRaster.countryIdPixels[sourceOffset]
      + countryRaster.countryIdPixels[sourceOffset + 1] * 256
      + countryRaster.countryIdPixels[sourceOffset + 2] * 65536
    const country = countryRaster.countriesById[countryId] || null
    return country && counts.has(country.iso) ? country : null
  }

  const updateTooltip = (radius, center) => {
    if (!tooltip || !hoverPoint || dragging) {
      hideTooltip()
      return
    }
    const country = countryAtPoint(hoverPoint.x, hoverPoint.y, radius, center)
    if (!country) {
      hideTooltip()
      return
    }
    const label = document.documentElement.lang === "zh-Hans" ? country.zh : country.name
    tooltip.textContent = (label || country.name) + " · " + counts.get(country.iso)
    tooltip.hidden = false
    const tooltipWidth = tooltip.offsetWidth
    const tooltipHeight = tooltip.offsetHeight
    const preferredLeft = hoverPoint.x + 13
    const left = clamp(preferredLeft, 7, size - tooltipWidth - 7)
    const preferredTop = hoverPoint.y - tooltipHeight - 12
    const top = preferredTop < 7 ? hoverPoint.y + 14 : preferredTop
    tooltip.style.left = `${left}px`
    tooltip.style.top = `${clamp(top, 7, size - tooltipHeight - 7)}px`
  }

  const draw = (timestamp = 0) => {
    if (!canvas.isConnected) return
    if (!size) resize()
    const center = size / 2
    const radius = size * 0.405
    context.clearRect(0, 0, size, size)

    const sphere = context.createRadialGradient(center - radius * 0.2, center - radius * 0.24, radius * 0.08, center, center, radius * 1.05)
    sphere.addColorStop(0, "rgba(255, 254, 250, 0.98)")
    sphere.addColorStop(0.68, "rgba(248, 245, 238, 0.96)")
    sphere.addColorStop(1, "rgba(229, 222, 211, 0.9)")
    context.beginPath()
    context.arc(center, center, radius, 0, Math.PI * 2)
    context.fillStyle = sphere
    context.fill()

    context.save()
    context.beginPath()
    context.arc(center, center, radius, 0, Math.PI * 2)
    context.clip()

    for (const latitude of [-60, -30, 0, 30, 60]) {
      const points = []
      for (let longitude = -180; longitude <= 180; longitude += 2) points.push([longitude, latitude])
      strokePath(points, radius, center, "rgba(70, 63, 55, 0.13)", latitude === 0 ? 0.7 : 0.5)
    }
    for (let longitude = -150; longitude <= 180; longitude += 30) {
      const points = []
      for (let latitude = -88; latitude <= 88; latitude += 2) points.push([longitude, latitude])
      strokePath(points, radius, center, "rgba(70, 63, 55, 0.11)", 0.5)
    }

    if (countryTexture) {
      countrySurface = countryTexture.render(longitudeRotation, latitudeRotation)
    }
    if (countrySurface) {
      context.imageSmoothingEnabled = true
      context.drawImage(countrySurface, center - radius, center - radius, radius * 2, radius * 2)
    }

    const edgeShade = context.createRadialGradient(center - radius * 0.16, center - radius * 0.18, radius * 0.25, center, center, radius * 1.02)
    edgeShade.addColorStop(0.68, "rgba(76, 62, 48, 0)")
    edgeShade.addColorStop(1, "rgba(76, 62, 48, 0.1)")
    context.fillStyle = edgeShade
    context.fillRect(center - radius, center - radius, radius * 2, radius * 2)
    context.restore()

    context.beginPath()
    context.arc(center, center, radius, 0, Math.PI * 2)
    context.strokeStyle = "rgba(66, 56, 47, 0.42)"
    context.lineWidth = Math.max(0.85, size * 0.0018)
    context.stroke()
    updateTooltip(radius, center)
    canvas.closest(".globe")?.classList.add("is-rendered")
  }

  const animate = (timestamp) => {
    if (!canvas.isConnected) {
      resizeObserver?.disconnect()
      return
    }
    const elapsed = lastFrame ? Math.min(timestamp - lastFrame, 34) : 16
    lastFrame = timestamp
    if (!dragging && motion) {
      longitudeRotation += elapsed * autoRotationSpeed
      if (Math.abs(dragVelocity) > 0.00001) {
        longitudeRotation += dragVelocity * elapsed
        dragVelocity *= Math.pow(0.88, elapsed / 16)
      }
    }
    draw(timestamp)
    if (motion) requestAnimationFrame(animate)
  }

  const drawAfterInteraction = () => {
    if (!motion) draw(performance.now())
  }

  canvas.addEventListener("pointerdown", (event) => {
    dragging = true
    hoverPoint = null
    hideTooltip()
    dragVelocity = 0
    dragOrigin = {
      x: event.clientX,
      y: event.clientY,
      longitudeRotation,
      latitudeRotation,
      lastX: event.clientX,
      lastTime: performance.now(),
    }
    canvas.classList.add("is-dragging")
    canvas.setPointerCapture(event.pointerId)
  })

  canvas.addEventListener("pointermove", (event) => {
    if (!dragging || !dragOrigin) {
      const bounds = canvas.getBoundingClientRect()
      hoverPoint = {
        x: (event.clientX - bounds.left) * size / bounds.width,
        y: (event.clientY - bounds.top) * size / bounds.height,
      }
      updateTooltip(size * 0.405, size / 2)
      return
    }
    const now = performance.now()
    const elapsed = Math.max(8, now - dragOrigin.lastTime)
    const sensitivity = Math.PI * 1.55 / size
    longitudeRotation = dragOrigin.longitudeRotation + (event.clientX - dragOrigin.x) * sensitivity
    latitudeRotation = clamp(dragOrigin.latitudeRotation + (event.clientY - dragOrigin.y) * sensitivity * 0.62, -0.5, 0.5)
    dragVelocity = clamp((event.clientX - dragOrigin.lastX) * sensitivity / elapsed, -0.0045, 0.0045)
    dragOrigin.lastX = event.clientX
    dragOrigin.lastTime = now
    drawAfterInteraction()
  })

  const finishDrag = (event) => {
    if (!dragging) return
    const origin = dragOrigin
    const wasTap = origin && Math.hypot(event.clientX - origin.x, event.clientY - origin.y) < 5
    dragging = false
    dragOrigin = null
    canvas.classList.remove("is-dragging")
    if (canvas.hasPointerCapture(event.pointerId)) canvas.releasePointerCapture(event.pointerId)
    if (wasTap) {
      const bounds = canvas.getBoundingClientRect()
      hoverPoint = {
        x: (event.clientX - bounds.left) * size / bounds.width,
        y: (event.clientY - bounds.top) * size / bounds.height,
      }
    }
    drawAfterInteraction()
    if (wasTap) updateTooltip(size * 0.405, size / 2)
  }

  canvas.addEventListener("pointerup", finishDrag)
  canvas.addEventListener("pointercancel", finishDrag)
  canvas.addEventListener("pointerleave", () => {
    if (dragging) return
    hoverPoint = null
    hideTooltip()
  })
  canvas.addEventListener("keydown", (event) => {
    if (!["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"].includes(event.key)) return
    event.preventDefault()
    if (event.key === "ArrowLeft") longitudeRotation -= 0.12
    if (event.key === "ArrowRight") longitudeRotation += 0.12
    if (event.key === "ArrowUp") latitudeRotation = clamp(latitudeRotation - 0.08, -0.5, 0.5)
    if (event.key === "ArrowDown") latitudeRotation = clamp(latitudeRotation + 0.08, -0.5, 0.5)
    dragVelocity = 0
    draw(performance.now())
  })

  resize()
  resizeObserver = new ResizeObserver(resize)
  resizeObserver.observe(canvas)
  requestAnimationFrame(motion ? animate : draw)
}

initGlobe().catch(() => { document.querySelector(".home-network__legend").hidden = true })
