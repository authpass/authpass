package design.codeux.authpass

import design.codeux.autofill_service.WebDomain
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WebScopeTest {
    private data class Node(
        val website: WebDomain? = null,
        val target: Boolean = false,
        val children: List<Node> = emptyList()
    )

    private val site = WebDomain("https", "login.example.com")
    private val field = Node(target = true)
    private val form = Node(site, children = listOf(Node(children = listOf(field))))

    private fun inspect(vararg windows: Node) = inspectWebScope(
        roots = windows.asSequence(),
        children = { it.children.asSequence() },
        website = { it.website },
        isTarget = { it.target }
    )

    @Test
    fun acceptsOnlyFieldsInsideTheSingleDocument() {
        assertTrue(inspect(form, Node()).coversAllTargets)
        assertTrue(inspect(Node(site, target = true)).coversAllTargets)
        assertFalse(inspect(Node(site)).coversAllTargets)
        assertFalse(inspect(Node(children = listOf(form, field))).coversAllTargets)
        assertFalse(inspect(form, field).coversAllTargets)
        assertFalse(inspect(field, form).coversAllTargets)
    }

    @Test
    fun keepsConflictingClaimsForTheWarning() {
        val alternate = WebDomain("http", site.domain)
        val scope = inspect(Node(alternate, children = listOf(form)))
        assertFalse(scope.coversAllTargets)
        assertEquals(setOf(site, alternate), scope.claims)
    }
}
